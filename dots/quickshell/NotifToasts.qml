import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland
import "."

// Janela flutuante de Toasts de Notificação Nativos do Quickshell
// Integrada com as cores do wallust, animações de entrada/saída,
// pausa no hover, botões de ação e suporte ao modo Não Perturbe.
PanelWindow {
    id: root

    // Posição ancorada (canto superior direito por padrão)
    anchors.top: true
    anchors.right: true
    margins.top: (ShellLayout.barEnabled && !ShellLayout.barVertical) ? Theme.waybarHeight + 12 : 16
    margins.right: 16

    WlrLayershell.namespace: "quickshell-notifications"
    WlrLayershell.layer: WlrLayer.Overlay
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    focusable: false

    // Só fica visível enquanto houver toasts ativos e o DND estiver desligado
    // O progresso de cópias/extrações aparece mesmo no Não Perturbe: foi a
    // própria pessoa que pediu o trabalho.
    visible: (NotifService.activeToasts.length > 0 && !NotifService.dnd) || NotifService.visibleJobs.length > 0

    implicitWidth: 380
    implicitHeight: toastList.implicitHeight

    ColumnLayout {
        id: toastList
        width: parent.width
        spacing: 10

        // ---------- progresso de cópias, extrações e compactações ----------
        Repeater {
            model: NotifService.visibleJobs
            delegate: Rectangle {
                id: job
                required property var modelData
                readonly property var j: NotifService.jobMap[modelData] || ({ state: "done", percent: -1 })
                readonly property bool running: j.state === "running"
                readonly property real frac: j.percent >= 0 ? Math.min(1, j.percent / 100)
                                           : (j.total > 0 ? Math.min(1, j.processed / j.total) : -1)
                function fmtBytes(b) {
                    const u = ["B", "KB", "MB", "GB", "TB"];
                    let i = 0, v = b;
                    while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
                    return (i === 0 ? v : v.toFixed(v < 10 ? 1 : 0)) + " " + u[i];
                }
                function fmtTime(s) {
                    s = Math.round(s);
                    if (s < 60) return s + " s";
                    if (s < 3600) return Math.floor(s / 60) + " min " + (s % 60) + " s";
                    return Math.floor(s / 3600) + " h " + Math.floor((s % 3600) / 60) + " min";
                }
                readonly property string fileName: {
                    const v = j.value1 || j.value2 || "";
                    const cut = v.replace(/\/+$/, "").split("/");
                    return cut[cut.length - 1] || v;
                }
                readonly property string detail: {
                    if (j.state === "done") return Theme.t("jobs.done", "Concluído");
                    if (j.state === "canceled") return Theme.t("jobs.canceled", "Cancelado");
                    if (j.state === "error") return j.error || Theme.t("jobs.failed", "Falhou");
                    const parts = [];
                    if (j.total > 0) parts.push(fmtBytes(j.processed) + " / " + fmtBytes(j.total));
                    else if (j.totalFiles > 0) parts.push(Theme.t("jobs.files", "%1 de %2 arquivos").replace("%1", j.files).replace("%2", j.totalFiles));
                    if (j.speed > 0) {
                        parts.push(fmtBytes(j.speed) + "/s");
                        if (j.total > j.processed)
                            parts.push(Theme.t("jobs.remaining", "faltam %1").replace("%1", fmtTime((j.total - j.processed) / j.speed)));
                    }
                    return parts.join(" · ");
                }

                Layout.preferredWidth: 380
                Layout.preferredHeight: jobCol.implicitHeight + 24
                radius: Theme.tileRadius
                color: Theme.tile
                border.width: 1
                border.color: j.state === "error" ? Theme.critical : Theme.border

                ColumnLayout {
                    id: jobCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        IconImage {
                            implicitSize: 28
                            source: Quickshell.iconPath(job.j.icon || job.j.entry || "", "preferences-system-windows")
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                Layout.fillWidth: true
                                text: job.j.title || job.j.app
                                elide: Text.ElideRight
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: Theme.textColor
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: text !== ""
                                text: job.fileName
                                elide: Text.ElideMiddle
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.subtext
                            }
                        }
                        Text {
                            visible: job.frac >= 0
                            text: Math.round(job.frac * 100) + "%"
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: job.running ? Theme.primary : Theme.subtext
                        }
                    }

                    // Barra: sem porcentagem conhecida, um trecho que corre.
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 6
                        radius: 3
                        color: Theme.tileHigh
                        clip: true
                        Rectangle {
                            visible: job.frac >= 0
                            height: parent.height
                            radius: 3
                            width: parent.width * Math.max(0, job.frac)
                            color: job.j.state === "error" ? Theme.critical : Theme.primary
                            Behavior on width { NumberAnimation { duration: 240 } }
                        }
                        Rectangle {
                            id: indet
                            visible: job.frac < 0 && job.running
                            height: parent.height
                            radius: 3
                            width: parent.width * 0.3
                            color: Theme.primary
                            NumberAnimation on x {
                                running: indet.visible
                                from: -indet.width; to: indet.parent.width
                                duration: 1200; loops: Animation.Infinite
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            Layout.fillWidth: true
                            text: job.detail
                            elide: Text.ElideRight
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: job.j.state === "error" ? Theme.critical : Theme.subtext
                        }
                        Rectangle {
                            visible: job.running && job.j.cancelable
                            implicitWidth: cancelTxt.implicitWidth + 18
                            implicitHeight: 24
                            radius: 8
                            color: cancelArea.containsMouse ? Theme.withAlpha(Theme.critical, 0.25) : Theme.tileHigh
                            Text {
                                id: cancelTxt
                                anchors.centerIn: parent
                                text: Theme.t("jobs.cancel", "Cancelar")
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: cancelArea.containsMouse ? Theme.critical : Theme.textColor
                            }
                            MouseArea {
                                id: cancelArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Quickshell.execDetached(["rice-jobs", "cancel", String(job.j.id)])
                            }
                        }
                    }
                }
                MouseArea {
                    // Clique num terminado tira da lista na hora.
                    anchors.fill: parent
                    z: -1
                    enabled: !job.running
                    onClicked: Quickshell.execDetached(["rice-jobs", "dismiss", String(job.j.id)])
                }
            }
        }

        Repeater {
            model: NotifService.activeToasts

            delegate: Rectangle {
                id: card
                required property var modelData
                required property int index
                readonly property string imageSource: {
                    const im = modelData.image || "";
                    if (!im || !(im.includes("/") || /\.(png|jpe?g|webp)$/i.test(im))) return "";
                    return im.startsWith("/") ? "file://" + im : im;
                }
                readonly property bool hasImage: imageSource !== ""
                readonly property string otpCode: {
                    const txt = ((modelData.summary || "") + " " + (modelData.body || "")).replace(/<[^>]+>/g, " ");
                    if (!/(c[oó]digo|code|otp|token|pin|verific|login|acesso|auth|seguran|security|confirm|2fa)/i.test(txt)) return "";
                    const m = txt.match(/\b(\d{4,8})\b/);
                    return m ? m[1] : "";
                }
                property bool otpCopied: false

                Layout.preferredWidth: 380
                Layout.preferredHeight: contentCol.implicitHeight + 24
                radius: ShellCustomization.cardRadius
                color: modelData.urgency === 2 ? Theme.withAlpha(Theme.critical, 0.25)
                     : (hoverArea.containsMouse ? Theme.tileHigh : Theme.tile)
                border.width: ShellCustomization.cardBorderW
                border.color: modelData.urgency === 2 ? Theme.critical
                            : (hoverArea.containsMouse ? Theme.primary : Theme.withAlpha(Theme.primary, 0.45))
                Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
                Behavior on border.color { ColorAnimation { duration: Theme.ms(110) } }

                // Arrastar para a direita dispensa (o layout controla o x, então
                // o deslocamento vai num Translate).
                // Arrastar para baixo expande (texto inteiro, para de sumir
                // sozinha); para cima recolhe. A direção sai dos primeiros 8 px.
                property real dragX: 0
                property real dragY: 0
                property bool expanded: false
                transform: Translate { x: card.dragX; y: card.dragY * 0.4 }
                opacity: 1 - Math.min(0.8, card.dragX / 300)
                Behavior on dragX { enabled: !hoverArea.pressed; NumberAnimation { duration: Theme.ms(180); easing.type: Easing.OutCubic } }
                Behavior on dragY { enabled: !hoverArea.pressed; NumberAnimation { duration: Theme.ms(180); easing.type: Easing.OutCubic } }
                Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.ms(200); easing.type: Easing.OutCubic } }
                // Dispensar desliza para fora antes de sumir.
                Timer { id: goAway; interval: 170; onTriggered: NotifService.dismissToast(card.modelData.id) }
                function swipeAway() { card.dragX = 440; goAway.start(); }

                // Pausa o fechamento automático enquanto o cursor estiver sobre a notificação
                Timer {
                    id: dismissTimer
                    interval: modelData.expireTimeout > 0 ? modelData.expireTimeout : (modelData.urgency === 2 ? 15000 : NotifService.defaultTimeout)
                    running: !hoverArea.containsMouse && !card.expanded
                    repeat: false
                    onTriggered: NotifService.dismissToast(card.modelData.id)
                }

                MouseArea {
                    id: hoverArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    property real pressX: 0
                    property real pressY: 0
                    property string dir: ""
                    property bool swiped: false
                    onPressed: mouse => { pressX = mouse.x; pressY = mouse.y; dir = ""; swiped = false; }
                    onPositionChanged: mouse => {
                        if (!pressed) return;
                        const dx = mouse.x - pressX, dy = mouse.y - pressY;
                        if (dir === "" && (Math.abs(dx) > 8 || Math.abs(dy) > 8)) {
                            dir = Math.abs(dx) > Math.abs(dy) ? "x" : "y";
                            swiped = true;
                        }
                        if (dir === "x") card.dragX = Math.max(0, dx);
                        else if (dir === "y") card.dragY = Math.max(-50, Math.min(80, dy));
                    }
                    onReleased: {
                        if (dir === "x") {
                            if (card.dragX > 120) card.swipeAway();
                            else card.dragX = 0;
                        } else if (dir === "y") {
                            if (card.dragY > 30) card.expanded = true;
                            else if (card.dragY < -20) card.expanded = false;
                            card.dragY = 0;
                        }
                    }
                    onClicked: {
                        if (swiped) return;
                        // Se houver ação default, dispara
                        if (card.modelData.actions && card.modelData.actions.length > 0) {
                            const def = card.modelData.actions.find(a => a.identifier === "default");
                            if (def && typeof def.invoke === "function") {
                                def.invoke();
                            }
                        }
                        NotifService.dismissToast(card.modelData.id);
                    }
                }

                ColumnLayout {
                    id: contentCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 8

                    // Linha principal: Ícone + Textos + Botão Fechar
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        // Quadrado da esquerda: a imagem da notificação (capa, print,
                        // prévia) recortada; sem imagem, o ícone do app. Antes a
                        // imagem vinha esticada embaixo do texto.
                        Item {
                            Layout.preferredWidth: card.hasImage ? 48 : 36
                            Layout.preferredHeight: card.hasImage ? 48 : 36
                            Layout.alignment: Qt.AlignTop

                        ClippingRectangle {
                            visible: card.hasImage
                            anchors.fill: parent
                            radius: 8
                            color: Theme.tileHigh
                            Image {
                                anchors.fill: parent
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                sourceSize.width: 96
                                sourceSize.height: 96
                                source: card.imageSource
                            }
                        }

                        ClippingRectangle {
                            // Com imagem, o ícone do app vira um selo no canto.
                            width: card.hasImage ? 20 : parent.width
                            height: width
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.rightMargin: card.hasImage ? -4 : 0
                            anchors.bottomMargin: card.hasImage ? -4 : 0
                            visible: !card.hasImage || notifIcon.visible
                            radius: card.hasImage ? 6 : 8
                            color: Theme.tileHigh

                            IconImage {
                                id: notifIcon
                                anchors.centerIn: parent
                                width: card.hasImage ? 16 : 24
                                height: width
                                source: NotifService.iconSource(card.modelData)
                                visible: status === Image.Ready
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: !notifIcon.visible
                                text: Theme.icons.bell
                                font.family: Theme.iconFontFamily
                                font.pixelSize: 18
                                color: card.modelData.urgency === 2 ? Theme.critical : Theme.primary
                            }
                        }
                        }

                        // Textos (App, Título, Mensagem)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Text {
                                    text: card.modelData.appName || Theme.t("notif.system", "Sistema")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.bold: true
                                    color: card.modelData.urgency === 2 ? Theme.critical : Theme.primary
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: (card.modelData.count || 1) > 1
                                        ? Theme.t("notif.more", "+%1").arg(card.modelData.count - 1)
                                        : Theme.t("notif.just_now", "Agora")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    color: Theme.subtext
                                }
                            }

                            Text {
                                text: card.modelData.summary || ""
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                font.bold: true
                                color: Theme.textColor
                                elide: Text.ElideRight
                                wrapMode: Text.WordWrap
                                maximumLineCount: card.expanded ? 6 : 2
                                Layout.fillWidth: true
                                visible: text.length > 0
                            }

                            Text {
                                id: bodyText
                                text: card.modelData.body || ""
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.subtext
                                wrapMode: Text.Wrap
                                maximumLineCount: card.expanded ? 40 : 6
                                elide: Text.ElideRight
                                textFormat: Text.StyledText
                                Layout.fillWidth: true
                                visible: text.length > 0
                            }
                        }

                        // Botão Fechar (X)
                        Rectangle {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            Layout.alignment: Qt.AlignTop
                            radius: 12
                            color: closeArea.containsMouse ? Theme.tileHigh : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: Theme.icons.close
                                font.family: Theme.iconFontFamily
                                font.pixelSize: 12
                                color: closeArea.containsMouse ? Theme.textColor : Theme.subtext
                            }

                            MouseArea {
                                id: closeArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: NotifService.dismissToast(card.modelData.id)
                            }
                        }
                    }

                    // Barra de progresso (se fornecida via hint "value")
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 4
                        radius: 2
                        color: Theme.tileHigh
                        visible: card.modelData.progress >= 0

                        Rectangle {
                            width: parent.width * Math.min(1.0, Math.max(0.0, card.modelData.progress / 100))
                            height: parent.height
                            radius: 2
                            color: Theme.primary
                        }
                    }

                    // Setinha: há texto cortado (ou já está expandida). Clique ou
                    // arraste para baixo/cima.
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: -4
                        visible: bodyText.truncated || card.expanded
                        text: Theme.icons.chevronRight
                        rotation: card.expanded ? -90 : 90
                        Behavior on rotation { NumberAnimation { duration: Theme.ms(160) } }
                        font.family: Theme.iconFontFamily
                        font.pixelSize: 16
                        color: chevArea.containsMouse ? Theme.textColor : Theme.subtext
                        MouseArea {
                            id: chevArea
                            anchors.fill: parent
                            anchors.margins: -6
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: card.expanded = !card.expanded
                        }
                    }

                    // Botão rápido de 1 clique para copiar código 2FA/OTP detectado
                    UiButton {
                        visible: card.otpCode !== ""
                        Layout.fillWidth: true
                        icon: card.otpCopied ? Theme.icons.check : Theme.icons.copy
                        text: card.otpCopied
                            ? Theme.t("notif.otp_copied", "Código copiado!")
                            : Theme.t("notif.otp_copy", "Copiar código ") + card.otpCode
                        variant: "primary"
                        fontSize: 11
                        hPad: 10
                        vPad: 5
                        onClicked: {
                            Quickshell.execDetached(["wl-copy", card.otpCode]);
                            card.otpCopied = true;
                        }
                    }

                    // Botões de Ação Interativos
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        visible: card.modelData.actions && card.modelData.actions.filter(a => a.identifier !== "default").length > 0

                        Repeater {
                            model: card.modelData.actions ? card.modelData.actions.filter(a => a.identifier !== "default") : []

                            delegate: Rectangle {
                                id: actBtn
                                required property var modelData
                                Layout.preferredHeight: 28
                                Layout.fillWidth: true
                                radius: ShellCustomization.controlRadius - 2
                                color: actMouse.pressed ? Theme.withAlpha(Theme.primary, 0.25)
                                     : (actMouse.containsMouse ? Theme.tileHigh : Theme.withAlpha(Theme.tileHigh, 0.55))
                                border.width: 1
                                border.color: actMouse.containsMouse ? Theme.primary : Theme.withAlpha(Theme.outline, 0.3)
                                scale: actMouse.pressed ? ShellCustomization.pressScale : 1
                                Behavior on color { ColorAnimation { duration: Theme.ms(100) } }
                                Behavior on scale { NumberAnimation { duration: Theme.ms(85) } }

                                Text {
                                    anchors.centerIn: parent
                                    text: actBtn.modelData.text || actBtn.modelData.identifier
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.bold: true
                                    color: Theme.textColor
                                }

                                MouseArea {
                                    id: actMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (actBtn.modelData && typeof actBtn.modelData.invoke === "function") {
                                            actBtn.modelData.invoke();
                                        }
                                        NotifService.dismissToast(card.modelData.id);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
