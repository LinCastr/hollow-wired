import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "."

// Modal flutuante de Bloco de Notas Rápido (Super + G) com múltiplas notas.
// Auto-save contínuo em ~/.config/hollow-wired/quicknotes.json.
PanelWindow {
    id: notesWindow

    property bool open: false
    property var notes: []
    property int activeIndex: 0
    property bool ready: false
    property bool _updatingEditor: false

    // Dimensões e posição redimensionáveis da janela
    property real cardWidth: 800
    property real cardHeight: 540
    property real cardX: -1
    property real cardY: -1
    property int fontSize: 13
    property bool findOpen: false
    // Último texto gravado: o FileView avisa da própria gravação, e recarregar
    // reescrevia o editor no meio da digitação (cursor pulava, desfazer sumia).
    property string _lastWritten: ""

    // Só mapeada aberta (e durante a animação de saída). Sempre mapeada, a
    // camada de tela inteira fechada gastava RAM no shell e composição no
    // Hyprland a cada frame.
    property bool _closing: false
    visible: open || _closing
    Connections {
        target: notesWindow
        function onOpenChanged() {
            if (!notesWindow.open) { notesWindow._closing = true; unmapTimer.restart(); }
        }
    }
    Timer { id: unmapTimer; interval: 300; onTriggered: notesWindow._closing = false }
    color: "transparent"
    focusable: true

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore

    mask: Region {
        width: notesWindow.open ? notesWindow.width : 0
        height: notesWindow.open ? notesWindow.height : 0
    }

    WlrLayershell.namespace: "quickshell-quicknotes"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: notesWindow.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    property var targetScreen: null
    screen: targetScreen || Theme.primaryScreen
    readonly property bool _openForScreen: notesWindow.open
    on_OpenForScreenChanged: if (_openForScreen) targetScreen = Theme.focusedScreen()

    // Persistência das preferências de tamanho e posição
    FileView {
        id: prefsFile
        path: Quickshell.env("HOME") + "/.config/hollow-wired/quicknotes-prefs.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const t = text().trim();
                if (t) {
                    const p = JSON.parse(t);
                    // Valores crus: o card limita pela tela nas próprias
                    // bindings (fechada, a janela não está mapeada e tem
                    // largura 0, o que encolhia tudo para o mínimo).
                    if (p.width && p.height) {
                        notesWindow.cardWidth = Math.max(500, p.width);
                        notesWindow.cardHeight = Math.max(340, p.height);
                    }
                    if (p.x !== undefined && p.y !== undefined) {
                        notesWindow.cardX = p.x;
                        notesWindow.cardY = p.y;
                    }
                    if (p.fontSize) notesWindow.fontSize = Math.max(9, Math.min(28, Math.round(p.fontSize)));
                }
            } catch (e) {}
        }
    }

    function saveWindowGeometry() {
        try {
            prefsFile.setText(JSON.stringify({
                x: Math.round(card.x),
                y: Math.round(card.y),
                width: Math.round(notesWindow.cardWidth),
                height: Math.round(notesWindow.cardHeight),
                fontSize: notesWindow.fontSize
            }, null, 2) + "\n");
        } catch (e) {}
    }

    // Persistência das notas em JSON
    FileView {
        id: notesFile
        path: Quickshell.env("HOME") + "/.config/hollow-wired/quicknotes.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            if (notesWindow.ready && text().trim() === notesWindow._lastWritten.trim()) return;
            try {
                const t = text().trim();
                if (t) {
                    const parsed = JSON.parse(t);
                    if (Array.isArray(parsed) && parsed.length > 0) {
                        notesWindow.notes = parsed;
                    } else {
                        notesWindow.initDefaultNote();
                    }
                } else {
                    notesWindow.initDefaultNote();
                }
            } catch (e) {
                console.log("QuickNotes: erro ao ler quicknotes.json:", e);
                notesWindow.initDefaultNote();
            } finally {
                notesWindow.ready = true;
                notesWindow.syncEditor();
            }
        }
        onLoadFailed: {
            notesWindow.ready = true;
            notesWindow.initDefaultNote();
        }
    }

    function initDefaultNote() {
        notesWindow.notes = [
            {
                id: Date.now().toString(),
                title: Theme.t("notes.quick", "Nota rápida"),
                customTitle: false,
                favorite: false,
                content: "Bem-vindo ao Quick Notes!\n\n• Suas notas salvam sozinhas continuamente.\n• Use Super + G para abrir ou fechar de qualquer lugar.\n• Crie novas notas, dê nomes, favorite e organize a ordem na barra lateral.",
                updatedAt: new Date().toISOString()
            }
        ];
        notesWindow.activeIndex = 0;
        notesWindow.saveNotes();
    }

    Timer {
        id: autoSaveTimer
        interval: 350
        repeat: false
        onTriggered: notesWindow.saveNotes()
    }

    function queueSave() {
        if (!notesWindow.ready) return;
        autoSaveTimer.restart();
    }

    function saveNotes() {
        if (!notesWindow.ready) return;
        try {
            notesWindow._lastWritten = JSON.stringify(notesWindow.notes, null, 2) + "\n";
            notesFile.setText(notesWindow._lastWritten);
        } catch (e) {
            console.log("QuickNotes: erro ao salvar:", e);
        }
    }

    function currentNote() {
        if (notesWindow.activeIndex >= 0 && notesWindow.activeIndex < notesWindow.notes.length) {
            return notesWindow.notes[notesWindow.activeIndex];
        }
        return null;
    }

    function syncEditor() {
        if (!noteArea || notesWindow.notes.length === 0) return;
        const cur = notesWindow.currentNote();
        if (!cur) return;
        notesWindow._updatingEditor = true;
        // Só troca o que mudou: reatribuir o mesmo texto zera cursor e desfazer.
        if (titleField && titleField.text !== (cur.title || "")) titleField.text = cur.title || "";
        if (noteArea.text !== (cur.content || "")) noteArea.text = cur.content || "";
        notesWindow._updatingEditor = false;
    }

    function createNote() {
        const newNote = {
            id: Date.now().toString(),
            title: Theme.t("notes.new", "Nova nota"),
            customTitle: false,
            favorite: false,
            content: "",
            updatedAt: new Date().toISOString()
        };
        const updated = [newNote].concat(notesWindow.notes);
        notesWindow.notes = updated;
        notesWindow.activeIndex = 0;
        notesWindow.syncEditor();
        if (titleField) titleField.forceActiveFocus();
        notesWindow.saveNotes();
    }

    function deleteNote(idx) {
        if (idx < 0 || idx >= notesWindow.notes.length) return;
        const copy = notesWindow.notes.slice();
        copy.splice(idx, 1);
        if (copy.length === 0) {
            copy.push({
                id: Date.now().toString(),
                title: Theme.t("notes.new", "Nova nota"),
                customTitle: false,
                favorite: false,
                content: "",
                updatedAt: new Date().toISOString()
            });
        }
        notesWindow.notes = copy;
        if (notesWindow.activeIndex >= copy.length) {
            notesWindow.activeIndex = Math.max(0, copy.length - 1);
        }
        notesWindow.syncEditor();
        notesWindow.saveNotes();
    }

    function toggleFavorite(idx) {
        if (idx < 0 || idx >= notesWindow.notes.length) return;
        const copy = notesWindow.notes.slice();
        const note = Object.assign({}, copy[idx]);
        note.favorite = !note.favorite;
        note.updatedAt = new Date().toISOString();
        copy[idx] = note;
        notesWindow.notes = copy;
        notesWindow.saveNotes();
    }

    function moveNote(fromIdx, toIdx) {
        if (fromIdx < 0 || fromIdx >= notesWindow.notes.length) return;
        if (toIdx < 0 || toIdx >= notesWindow.notes.length || fromIdx === toIdx) return;
        const copy = notesWindow.notes.slice();
        const item = copy.splice(fromIdx, 1)[0];
        copy.splice(toIdx, 0, item);
        notesWindow.notes = copy;
        notesWindow.activeIndex = toIdx;
        notesWindow.saveNotes();
    }

    function pinCurrentNote() {
        if (!notesWindow.notes || notesWindow.notes.length === 0) return;
        const cur = notesWindow.currentNote();
        if (!cur) return;
        const isPinned = cur.pinned === true;
        if (isPinned) {
            cur.pinned = false;
            notesWindow.saveNotes();
            Quickshell.execDetached(["quickshell", "ipc", "call", "stickynote", "hide"]);
            return;
        }
        for (let i = 0; i < notesWindow.notes.length; i++) {
            notesWindow.notes[i].pinned = (i === notesWindow.activeIndex);
        }
        notesWindow.saveNotes();
        notesWindow.open = false;
        Quickshell.execDetached(["quickshell", "ipc", "call", "stickynote", "open"]);
    }

    // ---------- edição estilo VS Code ----------
    // insert()/remove() do TextEdit entram no desfazer; atribuir .text não.
    function _ls(pos) { return noteArea.text.lastIndexOf("\n", pos - 1) + 1; }
    function _le(pos) { const i = noteArea.text.indexOf("\n", pos); return i < 0 ? noteArea.length : i; }
    // Linhas tocadas pela seleção (ou a do cursor): [início, fim).
    function _block() {
        const a = noteArea.selectionStart, b = noteArea.selectionEnd;
        const endPos = (b > a && noteArea.text[b - 1] === "\n") ? b - 1 : b;
        return { s: _ls(a), e: _le(endPos) };
    }
    function _replace(a, b, str) {
        noteArea.remove(a, b);
        noteArea.insert(a, str);
    }
    function _reselect(a, b) {
        if (a === b) noteArea.cursorPosition = a;
        else noteArea.select(a, b);
    }
    function moveLines(dir) {
        const t = noteArea.text, k = _block();
        const a = noteArea.selectionStart, b = noteArea.selectionEnd;
        const block = t.slice(k.s, k.e);
        if (dir < 0) {
            if (k.s === 0) return;
            const ps = _ls(k.s - 1), prev = t.slice(ps, k.s - 1);
            _replace(ps, k.e, block + "\n" + prev);
            _reselect(a - prev.length - 1, b - prev.length - 1);
        } else {
            if (k.e >= t.length) return;
            const ne = _le(k.e + 1), next = t.slice(k.e + 1, ne);
            _replace(k.s, ne, next + "\n" + block);
            _reselect(a + next.length + 1, b + next.length + 1);
        }
    }
    function duplicateLines(dir) {
        const k = _block(), block = noteArea.text.slice(k.s, k.e);
        const a = noteArea.selectionStart, b = noteArea.selectionEnd;
        noteArea.insert(k.e, "\n" + block);
        if (dir > 0) _reselect(a + block.length + 1, b + block.length + 1);
        else _reselect(a, b);
    }
    function deleteLines() {
        const k = _block();
        if (k.e < noteArea.length) noteArea.remove(k.s, k.e + 1);
        else noteArea.remove(Math.max(0, k.s - 1), k.e);
    }
    // Ctrl+C / Ctrl+X sem seleção: a linha inteira.
    function copyLine(cut) {
        const pos = noteArea.cursorPosition, k = _block();
        noteArea.select(k.s, Math.min(k.e + 1, noteArea.length));
        if (cut) noteArea.cut();
        else { noteArea.copy(); noteArea.cursorPosition = pos; }
    }
    function _indentOf(pos) { return noteArea.text.slice(_ls(pos)).match(/^[ \t]*/)[0]; }
    function newLineBeside(above) {
        const pos = noteArea.cursorPosition, ind = _indentOf(pos);
        if (above) { const s = _ls(pos); noteArea.insert(s, ind + "\n"); noteArea.cursorPosition = s + ind.length; }
        else { const e = _le(pos); noteArea.insert(e, "\n" + ind); noteArea.cursorPosition = e + 1 + ind.length; }
    }
    function selectLine() {
        const k = _block();
        noteArea.select(k.s, Math.min(k.e + 1, noteArea.length));
    }
    // Ctrl+D: sem seleção, a palavra do cursor; com seleção, a próxima igual.
    function selectNextMatch() {
        const t = noteArea.text, sel = noteArea.selectedText;
        if (!sel) {
            const pos = noteArea.cursorPosition;
            let a = pos, b = pos;
            while (a > 0 && /[\p{L}\p{N}_]/u.test(t[a - 1])) a--;
            while (b < t.length && /[\p{L}\p{N}_]/u.test(t[b])) b++;
            if (b > a) noteArea.select(a, b);
            return;
        }
        let i = t.indexOf(sel, noteArea.selectionEnd);
        if (i < 0) i = t.indexOf(sel);
        if (i >= 0) noteArea.select(i, i + sel.length);
    }
    function indentLines(out) {
        const k = _block(), t = noteArea.text;
        const starts = [];
        for (let p = k.s; p <= k.e; p = t.indexOf("\n", p) + 1) {
            starts.push(p);
            if (t.indexOf("\n", p) < 0 || t.indexOf("\n", p) >= k.e) break;
        }
        let a = noteArea.selectionStart, b = noteArea.selectionEnd;
        for (let i = starts.length - 1; i >= 0; i--) {
            const p = starts[i];
            if (out) {
                const n = t.slice(p, p + 4).match(/^(\t| {1,4})?/)[0].length;
                if (!n) continue;
                noteArea.remove(p, p + n);
                if (p < a) a -= Math.min(n, a - p);
                b -= Math.min(n, Math.max(0, b - p));
            } else {
                noteArea.insert(p, "    ");
                if (p <= a) a += 4;
                b += 4;
            }
        }
        _reselect(a, b);
    }
    // Home: primeiro caractere da linha; de novo, a coluna 0.
    function smartHome() {
        const pos = noteArea.cursorPosition, s = _ls(pos);
        const first = s + _indentOf(pos).length;
        noteArea.cursorPosition = pos === first ? s : first;
    }
    // Enter numa lista continua a lista; item vazio encerra.
    function smartEnter() {
        const pos = noteArea.cursorPosition, s = _ls(pos);
        const line = noteArea.text.slice(s, pos);
        const m = line.match(/^(\s*)(?:([-*•])( \[[ xX]\])?|(\d+)([.)]))\s+/);
        if (m) {
            if (line.trim() === m[0].trim()) { noteArea.remove(s, pos); return true; }
            const mark = m[4] ? (parseInt(m[4]) + 1) + m[5] : m[2] + (m[3] ? " [ ]" : "");
            noteArea.insert(pos, "\n" + m[1] + mark + " ");
            return true;
        }
        const ind = line.match(/^[ \t]*/)[0];
        if (!ind) return false;
        noteArea.insert(pos, "\n" + ind);
        return true;
    }
    function switchNote(step) {
        const n = notesWindow.notes.length;
        if (n < 2) return;
        notesWindow.activeIndex = (notesWindow.activeIndex + step + n) % n;
        notesWindow.syncEditor();
    }
    function zoom(step) {
        notesWindow.fontSize = step === 0 ? 13 : Math.max(9, Math.min(28, notesWindow.fontSize + step));
        notesWindow.saveWindowGeometry();
    }
    function findNext(dir) {
        const q = findField.text.toLowerCase();
        if (!q) return;
        const hay = noteArea.text.toLowerCase();
        let i = dir > 0 ? hay.indexOf(q, noteArea.selectionEnd) : hay.lastIndexOf(q, noteArea.selectionStart - 1);
        if (i < 0) i = dir > 0 ? hay.indexOf(q) : hay.lastIndexOf(q);
        if (i >= 0) noteArea.select(i, i + q.length);
    }
    readonly property int findCount: {
        const q = findOpen && findField ? findField.text.toLowerCase() : "";
        if (!q) return 0;
        return noteArea.text.toLowerCase().split(q).length - 1;
    }

    function extractTitle(content) {
        if (!content) return Theme.t("notes.new", "Nova nota");
        const lines = content.trim().split("\n");
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim().replace(/^[#\-*>\s]+/, "");
            if (line.length > 0) {
                return line.slice(0, 32);
            }
        }
        return Theme.t("notes.new", "Nova nota");
    }

    onOpenChanged: {
        if (open) {
            notesWindow.syncEditor();
            if (noteArea) noteArea.forceActiveFocus();
        }
    }

    // Fundo escuro semitransparente para fechar ao clicar fora
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.55)
        opacity: notesWindow.open ? 1 : 0
        visible: opacity > 0

        Behavior on opacity { NumberAnimation { duration: 200 } }

        MouseArea {
            anchors.fill: parent
            onClicked: notesWindow.open = false
        }
    }

    function resizeFrom(area, mouse, horiz, vert) {
        const p = area.mapToItem(notesWindow, mouse.x, mouse.y);
        if (horiz) notesWindow.cardWidth = Math.max(500, Math.min(notesWindow.width - card.x - 10, p.x - card.x + 3));
        if (vert) notesWindow.cardHeight = Math.max(340, Math.min(notesWindow.height - card.y - 10, p.y - card.y + 3));
    }

    // Card flutuante com largura, altura e posição livres
    Rectangle {
        id: card
        x: notesWindow.cardX >= 0 ? Math.max(10, Math.min(notesWindow.width - width - 10, notesWindow.cardX))
            : Math.max(10, Math.round((notesWindow.width - width) / 2))
        y: notesWindow.cardY >= 0 ? Math.max(10, Math.min(notesWindow.height - height - 10, notesWindow.cardY))
            : Math.max(10, Math.round((notesWindow.height - height) / 2))
        width: Math.max(500, Math.min(notesWindow.width - 40, notesWindow.cardWidth))
        height: Math.max(340, Math.min(notesWindow.height - 40, notesWindow.cardHeight))
        radius: 20
        color: Theme.mix(Theme.background, "#000000", 0.40)
        border.color: Theme.withAlpha(Theme.primary, 0.35)
        border.width: 1
        clip: true

        scale: notesWindow.open ? 1 : 0.94
        opacity: notesWindow.open ? 1 : 0
        visible: opacity > 0

        Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutBack; easing.overshoot: 0.5 } }
        Behavior on opacity { NumberAnimation { duration: 180 } }

        MouseArea {
            anchors.fill: parent
            // Evita propagar cliques para o fundo
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // ---------------- Cabeçalho ----------------
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 52
                color: Theme.withAlpha(Theme.tile, 0.50)
                border.width: 1
                border.color: Theme.withAlpha(Theme.outline, 0.15)

                // Drag handle para mover a janela pelo cabeçalho
                MouseArea {
                    id: headerDragArea
                    anchors.fill: parent
                    anchors.rightMargin: 200 // Deixa espaço para os botões da direita
                    cursorShape: Qt.SizeAllCursor
                    drag.target: card
                    drag.minimumX: 10
                    drag.maximumX: notesWindow.width - card.width - 10
                    drag.minimumY: 10
                    drag.maximumY: notesWindow.height - card.height - 10
                    onReleased: {
                        notesWindow.cardX = card.x;
                        notesWindow.cardY = card.y;
                        card.x = Qt.binding(() => Math.max(10, Math.min(notesWindow.width - card.width - 10, notesWindow.cardX)));
                        card.y = Qt.binding(() => Math.max(10, Math.min(notesWindow.height - card.height - 10, notesWindow.cardY)));
                        notesWindow.saveWindowGeometry();
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 14
                    spacing: 10

                    Text {
                        text: "󰠮"
                        font.family: Theme.iconFontFamily
                        font.pixelSize: 18
                        color: Theme.primary
                    }

                    Text {
                        text: Theme.t("quicknotes.title", "Bloco de Notas Rápido")
                        font.family: Theme.fontFamily
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        color: Theme.textColor
                    }

                    Rectangle {
                        Layout.preferredWidth: 64
                        Layout.preferredHeight: 20
                        radius: 5
                        color: Theme.tileHigh
                        Text {
                            anchors.centerIn: parent
                            text: "Super + G"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            color: Theme.subtext
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Botão Destacar em Janela Flutuante (Sticky Note)
                    Rectangle {
                        Layout.preferredHeight: 28
                        Layout.preferredWidth: pinRow.implicitWidth + 18
                        radius: 6
                        color: pinBtnArea.containsMouse ? Theme.tileHigh : Theme.tile

                        readonly property bool isCurrentPinned: {
                            const cur = notesWindow.currentNote();
                            return cur && cur.pinned === true;
                        }

                        Row {
                            id: pinRow
                            anchors.centerIn: parent
                            spacing: 6
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "󰐃"
                                font.family: Theme.iconFontFamily
                                font.pixelSize: 13
                                color: Theme.primary
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: parent.parent.isCurrentPinned
                                    ? Theme.t("quicknotes.unpin", "Desafixar")
                                    : Theme.t("quicknotes.pin_window", "Destacar em Janela")
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                color: Theme.textColor
                            }
                        }

                        MouseArea {
                            id: pinBtnArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: notesWindow.pinCurrentNote()
                        }
                    }

                    // Botão Fechar
                    Rectangle {
                        Layout.preferredWidth: 30
                        Layout.preferredHeight: 30
                        radius: 15
                        color: closeArea.containsMouse ? Theme.withAlpha(Theme.critical, 0.22) : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            color: closeArea.containsMouse ? Theme.critical : Theme.subtext
                        }

                        MouseArea {
                            id: closeArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: notesWindow.open = false
                        }
                    }
                }
            }

            // ---------------- Corpo Principal (Split: Lista + Editor) ----------------
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Barra Lateral de Notas
                Rectangle {
                    Layout.preferredWidth: 240
                    Layout.fillHeight: true
                    color: Theme.withAlpha("#000000", 0.25)
                    border.width: 1
                    border.color: Theme.withAlpha(Theme.outline, 0.12)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8

                        // Botão Nova Nota
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            radius: 8
                            color: newNoteArea.containsMouse ? Theme.tileHigh : Theme.tile
                            Behavior on color { ColorAnimation { duration: 120 } }

                            Row {
                                anchors.centerIn: parent
                                spacing: 6
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "+"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                    color: Theme.primary
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Theme.t("quicknotes.new_note", "Nova nota")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: Theme.textColor
                                }
                            }

                            MouseArea {
                                id: newNoteArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: notesWindow.createNote()
                            }
                        }

                        // Lista de Notas
                        ListView {
                            id: notesListView
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 4
                            model: notesWindow.notes
                            boundsBehavior: Flickable.StopAtBounds

                            delegate: Rectangle {
                                id: noteItem
                                required property var modelData
                                required property int index

                                width: notesListView.width
                                height: 50
                                radius: 8
                                color: notesWindow.activeIndex === index
                                    ? Theme.tileHigh
                                    : (itemMouse.containsMouse ? Theme.withAlpha(Theme.tileHigh, 0.5) : "transparent")

                                MouseArea {
                                    id: itemMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        notesWindow.activeIndex = noteItem.index;
                                        notesWindow.syncEditor();
                                        if (noteArea) noteArea.forceActiveFocus();
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 6
                                    spacing: 4
                                    z: 2

                                    // Controles de Reorganização (Subir / Descer)
                                    Column {
                                        Layout.preferredWidth: 16
                                        Layout.alignment: Qt.AlignVCenter
                                        spacing: 2
                                        visible: itemMouse.containsMouse || notesWindow.activeIndex === noteItem.index

                                        Rectangle {
                                            width: 16
                                            height: 14
                                            radius: 3
                                            color: moveUpArea.containsMouse ? Theme.tileHigh : "transparent"
                                            opacity: noteItem.index > 0 ? 1 : 0.3

                                            Text {
                                                anchors.centerIn: parent
                                                text: "▲"
                                                font.pixelSize: 8
                                                color: Theme.subtext
                                            }

                                            MouseArea {
                                                id: moveUpArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                enabled: noteItem.index > 0
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: notesWindow.moveNote(noteItem.index, noteItem.index - 1)
                                            }
                                        }

                                        Rectangle {
                                            width: 16
                                            height: 14
                                            radius: 3
                                            color: moveDownArea.containsMouse ? Theme.tileHigh : "transparent"
                                            opacity: noteItem.index < notesWindow.notes.length - 1 ? 1 : 0.3

                                            Text {
                                                anchors.centerIn: parent
                                                text: "▼"
                                                font.pixelSize: 8
                                                color: Theme.subtext
                                            }

                                            MouseArea {
                                                id: moveDownArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                enabled: noteItem.index < notesWindow.notes.length - 1
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: notesWindow.moveNote(noteItem.index, noteItem.index + 1)
                                            }
                                        }
                                    }

                                    // Informações da Nota
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 4

                                            // Ícone de Fixada
                                            Text {
                                                text: "󰐃"
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 11
                                                color: Theme.primary
                                                visible: noteItem.modelData.pinned === true
                                            }

                                            // Ícone de Favorita
                                            Text {
                                                text: Theme.icons.star
                                                font.family: Theme.iconFontFamily
                                                font.pixelSize: 11
                                                color: "#f5a97f"
                                                visible: noteItem.modelData.favorite === true
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: noteItem.modelData.title || notesWindow.extractTitle(noteItem.modelData.content)
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: notesWindow.activeIndex === noteItem.index ? Font.DemiBold : Font.Normal
                                                color: notesWindow.activeIndex === noteItem.index ? Theme.textColor : Theme.subtext
                                                elide: Text.ElideRight
                                            }
                                        }

                                        Text {
                                            text: {
                                                const d = new Date(noteItem.modelData.updatedAt || Date.now());
                                                return Qt.formatDateTime(d, "dd/MM hh:mm");
                                            }
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            color: Theme.withAlpha(Theme.subtext, 0.65)
                                        }
                                    }

                                    // Botão Favoritar no Item
                                    Rectangle {
                                        Layout.preferredWidth: 20
                                        Layout.preferredHeight: 20
                                        radius: 10
                                        color: favItemArea.containsMouse ? Theme.withAlpha(Theme.tileHigh, 0.8) : "transparent"
                                        visible: noteItem.modelData.favorite === true || itemMouse.containsMouse

                                        Text {
                                            anchors.centerIn: parent
                                            text: noteItem.modelData.favorite ? Theme.icons.star : Theme.icons.starOutline
                                            font.family: Theme.iconFontFamily
                                            font.pixelSize: 12
                                            color: noteItem.modelData.favorite ? "#f5a97f" : Theme.subtext
                                        }

                                        MouseArea {
                                            id: favItemArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: notesWindow.toggleFavorite(noteItem.index)
                                        }
                                    }

                                    // Botão Excluir
                                    Rectangle {
                                        Layout.preferredWidth: 22
                                        Layout.preferredHeight: 22
                                        radius: 11
                                        color: delArea.containsMouse ? Theme.withAlpha(Theme.critical, 0.25) : "transparent"
                                        visible: itemMouse.containsMouse || notesWindow.activeIndex === noteItem.index

                                        Text {
                                            anchors.centerIn: parent
                                            text: "×"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 14
                                            font.weight: Font.Bold
                                            color: delArea.containsMouse ? Theme.critical : Theme.subtext
                                        }

                                        MouseArea {
                                            id: delArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: notesWindow.deleteNote(noteItem.index)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Editor de Texto
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: "transparent"

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 12

                        // Barra de Título da Nota + Favorito
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            TextInput {
                                id: titleField
                                Layout.fillWidth: true
                                font.family: Theme.fontFamily
                                font.pixelSize: 16
                                font.weight: Font.DemiBold
                                color: Theme.textColor
                                selectByMouse: true
                                selectionColor: Theme.primary
                                selectedTextColor: Theme.background
                                clip: true

                                Text {
                                    anchors.fill: parent
                                    text: Theme.t("quicknotes.title_placeholder", "Nome da nota...")
                                    font: parent.font
                                    color: Theme.withAlpha(Theme.subtext, 0.45)
                                    visible: !parent.text && !parent.activeFocus
                                }

                                onTextChanged: {
                                    if (!notesWindow.ready || notesWindow._updatingEditor) return;
                                    const cur = notesWindow.currentNote();
                                    if (!cur) return;
                                    const val = text.trim();
                                    if (val.length > 0) {
                                        cur.title = text;
                                        cur.customTitle = true;
                                    } else {
                                        cur.customTitle = false;
                                        cur.title = notesWindow.extractTitle(cur.content);
                                    }
                                    cur.updatedAt = new Date().toISOString();
                                    notesWindow.queueSave();
                                    notesWindow.notes = notesWindow.notes.slice();
                                }

                                Keys.onPressed: event => {
                                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Down) {
                                        if (noteArea) noteArea.forceActiveFocus();
                                        event.accepted = true;
                                    } else if (event.key === Qt.Key_Escape) {
                                        notesWindow.open = false;
                                        event.accepted = true;
                                    }
                                }
                            }

                            // Botão Favoritar na Barra do Editor
                            Rectangle {
                                Layout.preferredWidth: 30
                                Layout.preferredHeight: 30
                                radius: 15
                                color: favBtnArea.containsMouse ? Theme.tileHigh : "transparent"

                                readonly property bool isFav: {
                                    const cur = notesWindow.currentNote();
                                    return cur && cur.favorite === true;
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: parent.isFav ? Theme.icons.star : Theme.icons.starOutline
                                    font.family: Theme.iconFontFamily
                                    font.pixelSize: 16
                                    color: parent.isFav ? "#f5a97f" : Theme.subtext
                                }

                                MouseArea {
                                    id: favBtnArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: notesWindow.toggleFavorite(notesWindow.activeIndex)
                                }
                            }
                        }

                        // Linha divisória sutil
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: Theme.withAlpha(Theme.outline, 0.12)
                        }

                        // Busca (Ctrl+F): Enter próxima, Shift+Enter anterior, Esc fecha.
                        Rectangle {
                            visible: notesWindow.findOpen
                            Layout.fillWidth: true
                            Layout.preferredHeight: 30
                            radius: 7
                            color: Theme.tile
                            border.width: 1
                            border.color: findField.activeFocus ? Theme.primary : Theme.withAlpha(Theme.outline, 0.3)
                            onVisibleChanged: if (!visible) noteArea.forceActiveFocus()
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 8
                                Text {
                                    text: Theme.icons.magnify
                                    font.family: Theme.iconFontFamily
                                    font.pixelSize: 13
                                    color: Theme.subtext
                                }
                                TextInput {
                                    id: findField
                                    Layout.fillWidth: true
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.textColor
                                    selectByMouse: true
                                    clip: true
                                    onTextChanged: { noteArea.cursorPosition = noteArea.selectionStart; notesWindow.findNext(1); }
                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_F3) {
                                            notesWindow.findNext((event.modifiers & Qt.ShiftModifier) ? -1 : 1);
                                            event.accepted = true;
                                        } else if (event.key === Qt.Key_Escape) {
                                            notesWindow.findOpen = false;
                                            event.accepted = true;
                                        }
                                    }
                                    Text {
                                        anchors.fill: parent
                                        verticalAlignment: Text.AlignVCenter
                                        visible: findField.text === ""
                                        text: Theme.t("quicknotes.find", "Buscar na nota")
                                        font: findField.font
                                        color: Theme.subtext
                                    }
                                }
                                Text {
                                    visible: findField.text !== ""
                                    text: notesWindow.findCount > 0 ? String(notesWindow.findCount) : Theme.t("quicknotes.no_match", "nada")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: notesWindow.findCount > 0 ? Theme.subtext : Theme.critical
                                }
                            }
                        }

                        // Área de Conteúdo
                        // ScrollView em vez de Flickable: o Flickable tomava o arraste
                        // do mouse (selecionar texto virava rolagem) e não seguia o
                        // cursor quando a digitação passava do fim da área visível.
                        ScrollView {
                            id: flick
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true

                            ScrollBar.vertical: ScrollBar {
                                parent: flick
                                x: flick.width - width
                                height: flick.availableHeight
                                policy: flick.contentHeight > flick.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                                width: 6
                                contentItem: Rectangle {
                                    implicitWidth: 6
                                    radius: 3
                                    color: Theme.withAlpha(Theme.primary, 0.4)
                                }
                            }

                            TextArea {
                                id: noteArea
                                rightPadding: 12
                                wrapMode: TextArea.Wrap
                                persistentSelection: true
                                font.family: Theme.fontFamily
                                font.pixelSize: notesWindow.fontSize
                                color: Theme.textColor
                                selectionColor: Theme.primary
                                selectedTextColor: Theme.background
                                background: null
                                selectByMouse: true

                                placeholderText: Theme.t("quicknotes.placeholder", "Digite suas anotações aqui...")
                                placeholderTextColor: Theme.withAlpha(Theme.subtext, 0.5)

                                Keys.onPressed: event => {
                                    if (event.key === Qt.Key_Escape) {
                                        if (notesWindow.findOpen) notesWindow.findOpen = false;
                                        else notesWindow.open = false;
                                        event.accepted = true;
                                        return;
                                    }

                                    const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                                    const alt = (event.modifiers & Qt.AltModifier) !== 0;
                                    const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
                                    const up = event.key === Qt.Key_Up, down = event.key === Qt.Key_Down;
                                    const has = noteArea.selectionStart !== noteArea.selectionEnd;
                                    const k = event.key;
                                    let done = true;
                                    // Mover a nota na lista: Ctrl+Alt+↑/↓ (Alt+↑/↓ move a linha, como no VS Code).
                                    if (ctrl && alt && (up || down))
                                        notesWindow.moveNote(notesWindow.activeIndex, notesWindow.activeIndex + (up ? -1 : 1));
                                    else if (alt && shift && (up || down)) notesWindow.duplicateLines(up ? -1 : 1);
                                    else if (alt && !ctrl && (up || down)) notesWindow.moveLines(up ? -1 : 1);
                                    else if (ctrl && shift && k === Qt.Key_K) notesWindow.deleteLines();
                                    else if (ctrl && (k === Qt.Key_Return || k === Qt.Key_Enter)) notesWindow.newLineBeside(shift);
                                    else if (ctrl && !shift && k === Qt.Key_L) notesWindow.selectLine();
                                    else if (ctrl && !shift && k === Qt.Key_D) notesWindow.selectNextMatch();
                                    else if (ctrl && !shift && k === Qt.Key_Y) noteArea.redo();
                                    else if (ctrl && !shift && !has && (k === Qt.Key_C || k === Qt.Key_X)) notesWindow.copyLine(k === Qt.Key_X);
                                    else if ((ctrl && k === Qt.Key_BracketRight) || (!ctrl && k === Qt.Key_Tab && (has || shift)))
                                        notesWindow.indentLines(false);
                                    else if ((ctrl && k === Qt.Key_BracketLeft) || k === Qt.Key_Backtab) notesWindow.indentLines(true);
                                    else if (!ctrl && k === Qt.Key_Tab) noteArea.insert(noteArea.cursorPosition, "    ");
                                    else if (!ctrl && !shift && k === Qt.Key_Home) notesWindow.smartHome();
                                    else if (!ctrl && !shift && !alt && (k === Qt.Key_Return || k === Qt.Key_Enter)) done = notesWindow.smartEnter();
                                    else if (ctrl && k === Qt.Key_F) { notesWindow.findOpen = true; findField.forceActiveFocus(); findField.selectAll(); }
                                    else if (ctrl && k === Qt.Key_S) { autoSaveTimer.stop(); notesWindow.saveNotes(); }
                                    else if (ctrl && k === Qt.Key_N) notesWindow.createNote();
                                    else if (ctrl && (k === Qt.Key_PageDown || k === Qt.Key_Tab)) notesWindow.switchNote(1);
                                    else if (ctrl && (k === Qt.Key_PageUp || k === Qt.Key_Backtab)) notesWindow.switchNote(-1);
                                    else if (ctrl && (k === Qt.Key_Equal || k === Qt.Key_Plus)) notesWindow.zoom(1);
                                    else if (ctrl && k === Qt.Key_Minus) notesWindow.zoom(-1);
                                    else if (ctrl && k === Qt.Key_0) notesWindow.zoom(0);
                                    else done = false;
                                    if (done) { event.accepted = true; return; }

                                    // Navegação inteligente solicitada:
                                    // Seta para cima quando não tem linha em cima manda pro início (função Home).
                                    if (event.key === Qt.Key_Up && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
                                        // Primeira linha se o cursor visual estiver no topo do texto
                                        const curY = noteArea.cursorRectangle.y;
                                        const lineHeight = noteArea.cursorRectangle.height > 0 ? noteArea.cursorRectangle.height : 18;
                                        if (curY <= noteArea.topPadding + (lineHeight * 0.4)) {
                                            if (event.modifiers & Qt.ShiftModifier) {
                                                noteArea.select(noteArea.selectionEnd, 0);
                                            } else {
                                                noteArea.cursorPosition = 0;
                                            }
                                            event.accepted = true;
                                            return;
                                        }
                                    }

                                    // Seta para baixo quando não tem linha em baixo manda pro final (função End).
                                    if (event.key === Qt.Key_Down && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
                                        // Última linha se o cursor visual estiver na parte mais baixa do conteúdo
                                        const curY = noteArea.cursorRectangle.y;
                                        const lineHeight = noteArea.cursorRectangle.height > 0 ? noteArea.cursorRectangle.height : 18;
                                        if (curY + (lineHeight * 1.4) >= noteArea.contentHeight - noteArea.bottomPadding) {
                                            if (event.modifiers & Qt.ShiftModifier) {
                                                noteArea.select(noteArea.selectionStart, noteArea.length);
                                            } else {
                                                noteArea.cursorPosition = noteArea.length;
                                            }
                                            event.accepted = true;
                                            return;
                                        }
                                    }
                                }

                                onTextChanged: {
                                    if (!notesWindow.ready || notesWindow._updatingEditor) return;
                                    const cur = notesWindow.currentNote();
                                    if (cur && cur.content !== text) {
                                        cur.content = text;
                                        const oldTitle = cur.title;
                                        if (!cur.customTitle) {
                                            cur.title = notesWindow.extractTitle(text);
                                            if (titleField && !titleField.activeFocus) {
                                                notesWindow._updatingEditor = true;
                                                titleField.text = cur.title;
                                                notesWindow._updatingEditor = false;
                                            }
                                        }
                                        cur.updatedAt = new Date().toISOString();
                                        notesWindow.queueSave();
                                        // Reatribuir o array recria todos os itens da lista;
                                        // a cada tecla isso travava a digitação.
                                        if (cur.title !== oldTitle) notesWindow.notes = notesWindow.notes.slice();
                                    }
                                }
                            }
                        }

                        // Rodapé: posição do cursor e contagem, como no VS Code.
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            Text {
                                readonly property int ln: noteArea.text.slice(0, noteArea.cursorPosition).split("\n").length
                                readonly property int col: noteArea.cursorPosition - notesWindow._ls(noteArea.cursorPosition) + 1
                                readonly property int words: (noteArea.text.match(/\S+/g) || []).length
                                text: Theme.t("quicknotes.ln", "Ln") + " " + ln + ", " + Theme.t("quicknotes.col", "Col") + " " + col
                                    + "  ·  " + words + " " + Theme.t("quicknotes.words", "palavras")
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.subtext
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: Theme.t("quicknotes.hint", "Ctrl+F buscar · Alt+↑↓ mover linha · Ctrl+D selecionar igual · Ctrl+= zoom")
                                elide: Text.ElideRight
                                Layout.maximumWidth: parent.width * 0.6
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.withAlpha(Theme.subtext, 0.6)
                            }
                        }
                    }
                }
            }
        }

        // ---------------- Redimensionar: borda direita, borda inferior e canto ----------------
        // Antes só um quadrado de 22 px no canto; agora as duas bordas também.
        MouseArea {
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom; topMargin: 52; bottomMargin: 18 }
            width: 6
            z: 20
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.SizeHorCursor
            onPositionChanged: mouse => { if (pressed) notesWindow.resizeFrom(this, mouse, true, false); }
            onReleased: notesWindow.saveWindowGeometry()
        }
        MouseArea {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; rightMargin: 18 }
            height: 6
            z: 20
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.SizeVerCursor
            onPositionChanged: mouse => { if (pressed) notesWindow.resizeFrom(this, mouse, false, true); }
            onReleased: notesWindow.saveWindowGeometry()
        }
        MouseArea {
            anchors { right: parent.right; bottom: parent.bottom }
            width: 18
            height: 18
            z: 20
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.SizeFDiagCursor
            onPositionChanged: mouse => { if (pressed) notesWindow.resizeFrom(this, mouse, true, true); }
            onReleased: notesWindow.saveWindowGeometry()
            Canvas {
                anchors.fill: parent
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    ctx.strokeStyle = Theme.withAlpha(Theme.subtext, 0.45);
                    ctx.lineWidth = 1.5;
                    for (const o of [5, 10]) {
                        ctx.beginPath();
                        ctx.moveTo(o, 15);
                        ctx.lineTo(15, o);
                        ctx.stroke();
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "quicknotes"

        function toggle(): void {
            if (notesWindow.open) hide();
            else open();
        }

        function open(): void {
            if (notesFile) notesFile.reload();
            if (prefsFile) prefsFile.reload();
            notesWindow.open = true;
        }

        function show(): void {
            open();
        }

        function hide(): void {
            notesWindow.open = false;
        }
    }
}
