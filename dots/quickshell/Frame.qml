import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "."

// Moldura em volta da tela: borda fina (Theme.frameThickness) nas laterais e
// embaixo, colada na barra em cima, com os cantos internos arredondados.
// Usa 3 Rectangles nativos + 4 mini-Canvas apenas nos cantos (em vez de um
// Canvas de tela inteira 1920x1046), reduzindo o consumo de VRAM/CPU em >99%.
Scope {
    id: frameScope

    property bool hidden: false

    component InnerCorner: Canvas {
        id: corner
        property int cornerPos: 0 // 0=TL, 1=TR, 2=BL, 3=BR
        width: Theme.frameRadius
        height: Theme.frameRadius
        onPaint: {
            const ctx = getContext("2d");
            const r = width;
            ctx.reset();
            ctx.fillStyle = Theme.surface;
            ctx.beginPath();
            if (cornerPos === 0) {
                ctx.moveTo(0, 0);
                ctx.lineTo(r, 0);
                ctx.arc(r, r, r, -Math.PI / 2, Math.PI, true);
                ctx.closePath();
            } else if (cornerPos === 1) {
                ctx.moveTo(r, 0);
                ctx.lineTo(0, 0);
                ctx.arc(0, r, r, -Math.PI / 2, 0, false);
                ctx.closePath();
            } else if (cornerPos === 2) {
                ctx.moveTo(0, r);
                ctx.lineTo(r, r);
                ctx.arc(r, 0, r, Math.PI / 2, Math.PI, false);
                ctx.closePath();
            } else {
                ctx.moveTo(r, r);
                ctx.lineTo(0, r);
                ctx.arc(0, 0, r, Math.PI / 2, 0, true);
                ctx.closePath();
            }
            ctx.fill();
        }
        Connections {
            target: Theme
            function onBackgroundChanged() { corner.requestPaint(); }
            function onFrameRadiusChanged() { corner.requestPaint(); }
        }
    }

    PanelWindow {
        id: frame
        visible: !frameScope.hidden && Theme.frameThickness > 0
        color: "transparent"
        focusable: false
        anchors { top: true; bottom: true; left: true; right: true }
        margins.top: Theme.waybarHeight
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}

        WlrLayershell.namespace: "quickshell-frame"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        // Faixas nativas (GPU puro)
        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Theme.frameThickness
            color: Theme.surface
        }
        Rectangle {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Theme.frameThickness
            color: Theme.surface
        }
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: Theme.frameThickness
            color: Theme.surface
        }

        // 4 cantos internos arredondados (apenas ~18x18 px cada)
        InnerCorner {
            cornerPos: 0
            x: Theme.frameThickness
            y: 0
        }
        InnerCorner {
            cornerPos: 1
            x: parent.width - Theme.frameThickness - width
            y: 0
        }
        InnerCorner {
            cornerPos: 2
            x: Theme.frameThickness
            y: parent.height - Theme.frameThickness - height
        }
        InnerCorner {
            cornerPos: 3
            x: parent.width - Theme.frameThickness - width
            y: parent.height - Theme.frameThickness - height
        }

        IpcHandler {
            target: "frame"
            function setVisible(v: bool): void { frameScope.hidden = !v; }
        }
    }
}
