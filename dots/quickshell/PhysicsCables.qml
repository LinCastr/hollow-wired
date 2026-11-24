import QtQuick
import "."

// Cabos com física simulada (cordas Verlet leves) em camadas de profundidade:
// - Plano de fundo (mode === "bg"): cabos pendurados entre "postes/prédios" fora
//   da tela, em ângulos assimétricos (nunca 100% retos), com barriga natural de
//   gravidade, vento suave e pulsos lentos de sinal.
// - Plano da frente (mode === "eye"): cabos que se aproximam, conectam no contorno
//   do olho central (tensão suave + pulsos de dados + faísca de encaixe) e depois
//   se desconectam caindo naturalmente pela gravidade.
// Roda apenas enquanto `running` for true (zero custo quando fechada).
Item {
    id: root

    property bool running: true
    property string mode: "bg" // "bg" | "eye"
    property color accent: "#b55a65"
    property color linkColor: "#b55a65"
    property real eyeX: width / 2
    property real eyeY: height / 2
    property real eyeHalfW: 76
    property real eyeHalfH: 32
    property real mouseNormX: 0 // -0.5 .. 0.5 para efeito parallax de profundidade
    property real mouseNormY: 0

    // Estado da simulação em JS puro (zero criação de QML items por nó)
    property var ropes: []
    property real simTime: 0
    property bool initialized: false

    function _makeRope(x0, y0, x1, y1, segments, slack, depth, thickness, alpha, isEyeCable, eyeAngle) {
        const dx = x1 - x0, dy = y1 - y0;
        const dist = Math.max(10, Math.sqrt(dx * dx + dy * dy));
        const segLen = (dist * slack) / segments;
        const pts = [];
        for (let i = 0; i <= segments; i++) {
            const t = i / segments;
            const sag = Math.sin(t * Math.PI) * dist * (slack - 1.0) * 0.7;
            const px = x0 + dx * t;
            const py = y0 + dy * t + sag;
            pts.push({ x: px, y: py, ox: px, oy: py });
        }
        return {
            pts: pts,
            segLen: segLen,
            baseSegLen: segLen,
            x0: x0, y0: y0,
            x1: x1, y1: y1,
            depth: depth,
            thickness: thickness,
            alpha: alpha,
            phase: Math.random() * Math.PI * 2,
            windFreq: 0.55 + Math.random() * 0.55,
            pulsePos: Math.random(),
            pulseSpeed: 0.14 + Math.random() * 0.16,
            isEye: !!isEyeCable,
            eyeAngle: eyeAngle || 0,
            state: "hanging", // hanging | reaching | connected | detaching
            timer: 1.0 + Math.random() * 4.5,
            spark: 0,
            attachBlend: 0
        };
    }

    function initRopes() {
        const w = root.width, h = root.height;
        if (w < 60 || h < 60) return;
        const list = [];

        if (root.mode === "bg") {
            // Camada distante (depth 0): postes altos e tortos lá atrás, bem finos e sutis
            list.push(_makeRope(-40, h * 0.16, w + 40, h * 0.09, 14, 1.10, 0, 1.0, 0.20, false, 0));
            list.push(_makeRope(-40, h * 0.24, w + 40, h * 0.36, 14, 1.14, 0, 1.1, 0.22, false, 0));
            list.push(_makeRope(-40, h * 0.78, w + 40, h * 0.64, 14, 1.11, 0, 1.0, 0.18, false, 0));
            list.push(_makeRope(w * 0.12, -30, w + 35, h * 0.44, 13, 1.13, 0, 0.95, 0.17, false, 0));

            // Camada média (depth 1): cabos mais grossos e caídos em diagonal entre prédios fora da tela
            list.push(_makeRope(-35, h * 0.08, w + 35, h * 0.27, 15, 1.16, 1, 1.65, 0.36, false, 0));
            list.push(_makeRope(-35, h * 0.42, w + 35, h * 0.18, 15, 1.14, 1, 1.5, 0.32, false, 0));
            list.push(_makeRope(-35, h * 0.68, w * 0.78, h + 30, 13, 1.15, 1, 1.55, 0.30, false, 0));
            list.push(_makeRope(w * 0.24, h + 30, w + 35, h * 0.56, 13, 1.12, 1, 1.45, 0.28, false, 0));
        } else {
            // Cabos interativos do plano frontal (depth 2) que se ligam e desligam no olho central
            const specs = [
                { x0: -30,      y0: h * 0.14, ang: Math.PI * 0.88, delay: 0.6 },
                { x0: w + 30,   y0: h * 0.19, ang: Math.PI * 0.12, delay: 2.1 },
                { x0: -30,      y0: h * 0.58, ang: Math.PI * 1.12, delay: 3.8 },
                { x0: w + 30,   y0: h * 0.63, ang: -Math.PI * 0.12, delay: 5.2 }
            ];
            for (let i = 0; i < specs.length; i++) {
                const sp = specs[i];
                const tx = root.eyeX + Math.cos(sp.ang) * root.eyeHalfW;
                const ty = root.eyeY + Math.sin(sp.ang) * root.eyeHalfH;
                const r = _makeRope(sp.x0, sp.y0, tx, ty, 14, 1.24, 2, 1.9, 0.72, true, sp.ang);
                r.timer = sp.delay;
                // Começa o primeiro já se aproximando para o efeito aparecer rápido
                r.state = i === 0 ? "reaching" : "hanging";
                list.push(r);
            }
        }

        root.ropes = list;
        root.initialized = true;
    }

    onWidthChanged: initRopes()
    onHeightChanged: initRopes()
    Component.onCompleted: initRopes()

    function stepPhysics(dt) {
        if (!root.initialized) initRopes();
        const list = root.ropes;
        if (!list || list.length === 0) return;

        root.simTime += dt;
        const grav = 380 * dt * dt;

        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            const pts = r.pts;
            const n = pts.length;
            const last = n - 1;

            // Parallax por profundidade
            const pMul = r.depth === 0 ? 10 : (r.depth === 1 ? 22 : 34);
            const pxOff = root.mouseNormX * -pMul;
            const pyOff = root.mouseNormY * -pMul * 0.65;

            // Pulso de sinal viajando pelo cabo
            r.pulsePos = (r.pulsePos + r.pulseSpeed * dt) % 1.0;

            // Máquina de estados dos cabos do olho
            let targetX = r.x1 + pxOff;
            let targetY = r.y1 + pyOff;
            let pinEnd = !r.isEye;

            if (r.isEye) {
                const ex = root.eyeX + Math.cos(r.eyeAngle) * root.eyeHalfW;
                const ey = root.eyeY + Math.sin(r.eyeAngle) * root.eyeHalfH;
                targetX = ex;
                targetY = ey;
                r.timer -= dt;
                if (r.spark > 0) r.spark = Math.max(0, r.spark - dt * 2.4);

                if (r.state === "hanging") {
                    r.attachBlend = Math.max(0, r.attachBlend - dt * 2.5);
                    if (r.timer <= 0) {
                        r.state = "reaching";
                        r.timer = 1.6 + Math.random() * 0.8;
                    }
                } else if (r.state === "reaching") {
                    const tip = pts[last];
                    const ddx = ex - tip.x, ddy = ey - tip.y;
                    const dist = Math.sqrt(ddx * ddx + ddy * ddy);
                    // Força suave puxando a ponta até o encaixe no olho
                    const pull = Math.min(1, dt * 4.5);
                    tip.x += ddx * pull;
                    tip.y += ddy * pull;
                    tip.ox = tip.x - ddx * pull * 0.35;
                    tip.oy = tip.y - ddy * pull * 0.35;
                    r.attachBlend = Math.min(1, r.attachBlend + dt * 1.4);
                    if (dist < 10 || r.timer <= 0) {
                        r.state = "connected";
                        r.timer = 4.5 + Math.random() * 5.0;
                        r.spark = 1.0;
                        r.attachBlend = 1.0;
                    }
                } else if (r.state === "connected") {
                    pinEnd = true;
                    r.attachBlend = 1.0;
                    if (r.timer <= 0) {
                        r.state = "detaching";
                        r.timer = 0.35;
                        r.spark = 0.7;
                        // Pequeno impulso para fora ao desconectar
                        const tip = pts[last];
                        tip.ox = tip.x - (r.x0 < root.width / 2 ? -6 : 6);
                        tip.oy = tip.y + 4;
                    }
                } else if (r.state === "detaching") {
                    r.attachBlend = Math.max(0, r.attachBlend - dt * 3.0);
                    if (r.timer <= 0) {
                        r.state = "hanging";
                        r.timer = 3.2 + Math.random() * 4.5;
                    }
                }
            }

            // Integração Verlet nos nós internos (e na ponta livre se solto)
            const wind = Math.sin(root.simTime * r.windFreq + r.phase) * (r.depth === 0 ? 18 : 30) * dt * dt
                       + Math.cos(root.simTime * (r.windFreq * 1.7) + r.phase) * 10 * dt * dt;

            for (let k = 1; k < n; k++) {
                if (k === last && pinEnd) continue;
                const p = pts[k];
                const vx = (p.x - p.ox) * 0.975;
                const vy = (p.y - p.oy) * 0.975;
                p.ox = p.x;
                p.oy = p.y;
                p.x += vx + wind * (0.4 + 0.6 * (k / last));
                p.y += vy + grav;
            }

            // Âncora inicial presa no "poste" fora da tela
            pts[0].x = r.x0 + pxOff;
            pts[0].y = r.y0 + pyOff;
            if (pinEnd) {
                pts[last].x = targetX;
                pts[last].y = targetY;
            }

            // Restrição de comprimento (4 iterações: leve e firme)
            const sl = r.segLen;
            for (let it = 0; it < 4; it++) {
                pts[0].x = r.x0 + pxOff;
                pts[0].y = r.y0 + pyOff;
                if (pinEnd) {
                    pts[last].x = targetX;
                    pts[last].y = targetY;
                }
                for (let k = 0; k < last; k++) {
                    const a = pts[k], b = pts[k + 1];
                    const dx = b.x - a.x, dy = b.y - a.y;
                    const d = Math.sqrt(dx * dx + dy * dy) || 0.0001;
                    const diff = (d - sl) / d;
                    if (k === 0) {
                        b.x -= dx * diff;
                        b.y -= dy * diff;
                    } else if (k + 1 === last && pinEnd) {
                        a.x += dx * diff;
                        a.y += dy * diff;
                    } else {
                        a.x += dx * diff * 0.5;
                        a.y += dy * diff * 0.5;
                        b.x -= dx * diff * 0.5;
                        b.y -= dy * diff * 0.5;
                    }
                }
            }
        }
    }

    Timer {
        interval: 30 // ~33 fps: movimento físico bem fluido e muito leve em CPU
        running: root.running && root.visible
        repeat: true
        onTriggered: {
            root.stepPhysics(0.03);
            canvas.requestPaint();
        }
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            const list = root.ropes;
            if (!list || list.length === 0) return;

            for (let i = 0; i < list.length; i++) {
                const r = list[i];
                const pts = r.pts;
                if (pts.length < 3) continue;

                const baseCol = r.isEye && r.state === "connected" ? root.linkColor : root.accent;
                const a = r.isEye ? (0.34 + 0.48 * r.attachBlend) : r.alpha;

                // Desenho suave da corda por curvas quadráticas passando nos pontos médios
                ctx.beginPath();
                ctx.moveTo(pts[0].x, pts[0].y);
                for (let k = 1; k < pts.length - 1; k++) {
                    const mx = (pts[k].x + pts[k + 1].x) * 0.5;
                    const my = (pts[k].y + pts[k + 1].y) * 0.5;
                    ctx.quadraticCurveTo(pts[k].x, pts[k].y, mx, my);
                }
                const lastPt = pts[pts.length - 1];
                ctx.lineTo(lastPt.x, lastPt.y);

                // Sombra sutil nos cabos mais próximos para sensação de profundidade
                if (r.depth >= 1) {
                    ctx.lineWidth = r.thickness + 2.4;
                    ctx.strokeStyle = Qt.rgba(0, 0, 0, r.depth === 2 ? 0.35 : 0.22);
                    ctx.lineCap = "round";
                    ctx.stroke();
                }

                ctx.lineWidth = r.thickness;
                ctx.strokeStyle = Qt.rgba(baseCol.r, baseCol.g, baseCol.b, a);
                ctx.lineCap = "round";
                ctx.stroke();

                // Pulso luminoso correndo pelo cabo (mais visível quando conectado ao olho)
                if (!r.isEye || r.state === "connected") {
                    const idxF = r.pulsePos * (pts.length - 1);
                    const idx0 = Math.floor(idxF);
                    const idx1 = Math.min(pts.length - 1, idx0 + 1);
                    const frac = idxF - idx0;
                    const px = pts[idx0].x + (pts[idx1].x - pts[idx0].x) * frac;
                    const py = pts[idx0].y + (pts[idx1].y - pts[idx0].y) * frac;
                    ctx.beginPath();
                    ctx.arc(px, py, r.isEye ? 2.8 : (r.depth === 1 ? 1.8 : 1.2), 0, Math.PI * 2);
                    ctx.fillStyle = Qt.rgba(baseCol.r, baseCol.g, baseCol.b, r.isEye ? 0.92 : a * 1.6);
                    ctx.fill();
                }

                // Ponta/conector do cabo frontal e faísca ao conectar/desconectar do olho
                if (r.isEye) {
                    ctx.beginPath();
                    ctx.arc(lastPt.x, lastPt.y, r.state === "connected" ? 3.5 : 2.6, 0, Math.PI * 2);
                    ctx.fillStyle = Qt.rgba(baseCol.r, baseCol.g, baseCol.b, 0.9);
                    ctx.fill();

                    if (r.spark > 0.05) {
                        const sr = 6 + (1 - r.spark) * 16;
                        ctx.beginPath();
                        ctx.arc(lastPt.x, lastPt.y, sr, 0, Math.PI * 2);
                        ctx.lineWidth = 1.4;
                        ctx.strokeStyle = Qt.rgba(baseCol.r, baseCol.g, baseCol.b, r.spark * 0.85);
                        ctx.stroke();
                    }
                }
            }
        }
    }
}
