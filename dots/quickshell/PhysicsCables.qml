import QtQuick
import "."

// Cabos com física Verlet suave formados por números e símbolos estilo Matrix/Wired:
// - mode === "bg": cabos entre "postes/prédios" fora da tela em 2 planos de
//   profundidade, levemente caídos (nunca retos demais nem caídos em excesso)
//   com balanço calmo e parallax sutil.
// - mode === "eye": 2 cabos superiores (esquerda e direita) que se aproximam
//   lentamente e sem pulo até o olho central, fluem caracteres para dentro dele
//   por vários segundos e depois se soltam descendo suavemente pela gravidade.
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
    property real mouseNormX: 0
    property real mouseNormY: 0

    readonly property string alphabet: "0123456789ABCDEFΔΞΨΩΣΦΛΓΘΠ#@$%&*+=<>/\\|~^≡≈"

    property var ropes: []
    property real simTime: 0
    property bool initialized: false

    function _randGlyph() {
        return root.alphabet.charAt(Math.floor(Math.random() * root.alphabet.length));
    }

    function _makeRope(x0, y0, x1, y1, segments, slack, depth, glyphPx, alpha, isEyeCable, eyeAngle) {
        const dx = x1 - x0, dy = y1 - y0;
        const dist = Math.max(20, Math.sqrt(dx * dx + dy * dy));
        const segLen = (dist * slack) / segments;
        const pts = [];
        for (let i = 0; i <= segments; i++) {
            const t = i / segments;
            // Barriga sutil e realista (nunca reta demais, nunca exagerada)
            const sag = Math.sin(t * Math.PI) * dist * Math.max(0.03, (slack - 1.0)) * 0.55;
            const px = x0 + dx * t;
            const py = y0 + dy * t + sag;
            pts.push({ x: px, y: py, ox: px, oy: py });
        }
        const glyphCount = Math.max(12, Math.floor(dist / (glyphPx * 1.15)));
        const glyphs = [];
        for (let g = 0; g < glyphCount; g++) glyphs.push(_randGlyph());

        return {
            pts: pts,
            glyphs: glyphs,
            glyphPx: glyphPx,
            segLen: segLen,
            x0: x0, y0: y0,
            x1: x1, y1: y1,
            depth: depth,
            alpha: alpha,
            phase: Math.random() * Math.PI * 2,
            windFreq: 0.32 + Math.random() * 0.25,
            flowOffset: Math.random(),
            flowSpeed: 0.045 + Math.random() * 0.04,
            isEye: !!isEyeCable,
            eyeAngle: eyeAngle || 0,
            state: "hanging", // hanging | reaching | connected | detaching
            timer: 2.0 + Math.random() * 4.0,
            reachStartX: x0,
            reachStartY: y0,
            reachProgress: 0,
            reachDur: 3.0,
            spark: 0,
            attachBlend: 0
        };
    }

    function initRopes() {
        const w = root.width, h = root.height;
        if (w < 60 || h < 60) return;
        const list = [];

        if (root.mode === "bg") {
            // Plano distante (depth 0): cabos altos entre postes fora da tela, meio caídos (slack 1.03–1.05)
            list.push(_makeRope(-40, h * 0.14, w + 40, h * 0.08, 14, 1.035, 0, 9,  0.22, false, 0));
            list.push(_makeRope(-40, h * 0.28, w + 40, h * 0.21, 14, 1.045, 0, 9,  0.24, false, 0));
            list.push(_makeRope(-40, h * 0.84, w + 40, h * 0.76, 14, 1.035, 0, 9,  0.20, false, 0));

            // Plano médio (depth 1): cabos diagonais um pouco mais próximos, levemente mais caídos (slack 1.05–1.065)
            list.push(_makeRope(-35, h * 0.06, w + 35, h * 0.23, 15, 1.055, 1, 11, 0.36, false, 0));
            list.push(_makeRope(-35, h * 0.36, w + 35, h * 0.16, 15, 1.050, 1, 11, 0.32, false, 0));
            list.push(_makeRope(-35, h * 0.90, w + 35, h * 0.80, 14, 1.045, 1, 10, 0.26, false, 0));
        } else {
            // Apenas 2 cabos calmos e simétricos na metade superior (nunca cruzam as letras abaixo do olho)
            const specs = [
                { x0: -30,    y0: h * 0.15, ang: Math.PI * 0.92, state: "reaching", timer: 0.4 },
                { x0: w + 30, y0: h * 0.19, ang: Math.PI * 0.08, state: "hanging",  timer: 5.5 }
            ];
            for (let i = 0; i < specs.length; i++) {
                const sp = specs[i];
                const tx = root.eyeX + Math.cos(sp.ang) * root.eyeHalfW;
                const ty = root.eyeY + Math.sin(sp.ang) * root.eyeHalfH;
                const r = _makeRope(sp.x0, sp.y0, tx, ty, 14, 1.065, 2, 12, 0.72, true, sp.ang);
                // Posição inicial pendurada suave perto da lateral (não no meio do texto)
                const hangX = sp.x0 < w / 2 ? w * 0.18 : w * 0.82;
                const hangY = sp.y0 + h * 0.22;
                for (let k = 1; k < r.pts.length; k++) {
                    const t = k / (r.pts.length - 1);
                    r.pts[k].x = sp.x0 + (hangX - sp.x0) * t;
                    r.pts[k].y = sp.y0 + (hangY - sp.y0) * t + Math.sin(t * Math.PI) * 26;
                    r.pts[k].ox = r.pts[k].x;
                    r.pts[k].oy = r.pts[k].y;
                }
                r.state = sp.state;
                r.timer = sp.timer;
                r.reachStartX = r.pts[r.pts.length - 1].x;
                r.reachStartY = r.pts[r.pts.length - 1].y;
                r.reachProgress = 0;
                r.reachDur = 3.2;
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
        // Gravidade contida + damping alto = caimento natural sem chacoalhar nem exagerar
        const grav = 115 * dt * dt;

        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            const pts = r.pts;
            const n = pts.length;
            const last = n - 1;

            const pMul = r.depth === 0 ? 8 : (r.depth === 1 ? 16 : 22);
            const pxOff = root.mouseNormX * -pMul;
            const pyOff = root.mouseNormY * -pMul * 0.55;

            // Fluxo dos glifos estilo Matrix ao longo do cabo
            const flowMul = r.isEye ? (r.state === "connected" ? 2.1 : 0.45) : 0.8;
            r.flowOffset = (r.flowOffset + r.flowSpeed * flowMul * dt) % 1.0;
            // Troca esporádica e sutil de 1 caractere (efeito vivo sem poluir)
            if (Math.random() < 0.08) {
                const idx = Math.floor(Math.random() * r.glyphs.length);
                r.glyphs[idx] = _randGlyph();
            }

            let targetX = r.x1 + pxOff;
            let targetY = r.y1 + pyOff;
            let pinEnd = !r.isEye;

            if (r.isEye) {
                const ex = root.eyeX + Math.cos(r.eyeAngle) * root.eyeHalfW;
                const ey = root.eyeY + Math.sin(r.eyeAngle) * root.eyeHalfH;
                targetX = ex;
                targetY = ey;
                r.timer -= dt;
                if (r.spark > 0) r.spark = Math.max(0, r.spark - dt * 1.4);

                if (r.state === "hanging") {
                    r.attachBlend = Math.max(0, r.attachBlend - dt * 0.8);
                    // Limita altura máxima da ponta pendurada para não invadir a zona das letras
                    const maxHangY = root.eyeY + root.eyeHalfH + 34;
                    if (pts[last].y > maxHangY) {
                        pts[last].y = maxHangY;
                        pts[last].oy = maxHangY;
                    }
                    if (r.timer <= 0) {
                        r.state = "reaching";
                        r.reachStartX = pts[last].x;
                        r.reachStartY = pts[last].y;
                        r.reachProgress = 0;
                        r.reachDur = 2.8 + Math.random() * 0.9;
                    }
                } else if (r.state === "reaching") {
                    // Interpolação cúbica suave (zero pulo, zero teleporte!)
                    r.reachProgress = Math.min(1, r.reachProgress + dt / r.reachDur);
                    const t = r.reachProgress;
                    const ease = t * t * (3 - 2 * t); // smoothstep
                    // Arco sutil para cima enquanto alcança o olho
                    const arcY = -Math.sin(t * Math.PI) * 18;
                    const nx = r.reachStartX + (ex - r.reachStartX) * ease;
                    const ny = r.reachStartY + (ey - r.reachStartY) * ease + arcY;
                    pts[last].x = nx;
                    pts[last].y = ny;
                    pts[last].ox = nx;
                    pts[last].oy = ny;
                    pinEnd = true;
                    targetX = nx;
                    targetY = ny;
                    r.attachBlend = ease;

                    if (r.reachProgress >= 1) {
                        r.state = "connected";
                        r.timer = 9.0 + Math.random() * 6.0;
                        r.spark = 0.85;
                        r.attachBlend = 1.0;
                    }
                } else if (r.state === "connected") {
                    pinEnd = true;
                    r.attachBlend = 1.0;
                    if (r.timer <= 0) {
                        r.state = "detaching";
                        r.timer = 0.8;
                        r.spark = 0.45;
                        // Zera velocidade ao soltar para cair devagar e naturalmente (zero chicote!)
                        for (let k = 1; k < n; k++) {
                            pts[k].ox = pts[k].x;
                            pts[k].oy = pts[k].y;
                        }
                    }
                } else if (r.state === "detaching") {
                    r.attachBlend = Math.max(0, r.attachBlend - dt * 1.1);
                    if (r.timer <= 0) {
                        r.state = "hanging";
                        r.timer = 6.5 + Math.random() * 5.5;
                    }
                }
            }

            // Integração Verlet muito bem amortecida (movimento lento e orgânico)
            const wind = Math.sin(root.simTime * r.windFreq + r.phase) * (r.depth === 0 ? 7 : 12) * dt * dt;
            const damping = r.isEye ? 0.925 : 0.945;

            for (let k = 1; k < n; k++) {
                if (k === last && pinEnd) continue;
                const p = pts[k];
                const vx = (p.x - p.ox) * damping;
                const vy = (p.y - p.oy) * damping;
                p.ox = p.x;
                p.oy = p.y;
                p.x += vx + wind * (0.3 + 0.7 * (k / last));
                p.y += vy + grav;
            }

            pts[0].x = r.x0 + pxOff;
            pts[0].y = r.y0 + pyOff;
            if (pinEnd) {
                pts[last].x = targetX;
                pts[last].y = targetY;
            }

            // Restrição de comprimento (5 iterações para manter o cabo firme e sem elástico)
            const sl = r.segLen;
            for (let it = 0; it < 5; it++) {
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
        interval: 33 // ~30 fps estável e muito leve
        running: root.running && root.visible
        repeat: true
        onTriggered: {
            root.stepPhysics(0.033);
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

            ctx.textAlign = "center";
            ctx.textBaseline = "middle";

            for (let i = 0; i < list.length; i++) {
                const r = list[i];
                const pts = r.pts;
                if (pts.length < 3) continue;

                const baseCol = r.isEye && r.attachBlend > 0.5 ? root.linkColor : root.accent;
                const a = r.isEye ? (0.38 + 0.44 * r.attachBlend) : r.alpha;

                // 1. Fio-guia bem fino ligando os caracteres (dá leitura imediata de cabo)
                ctx.beginPath();
                ctx.moveTo(pts[0].x, pts[0].y);
                for (let k = 1; k < pts.length - 1; k++) {
                    const mx = (pts[k].x + pts[k + 1].x) * 0.5;
                    const my = (pts[k].y + pts[k + 1].y) * 0.5;
                    ctx.quadraticCurveTo(pts[k].x, pts[k].y, mx, my);
                }
                const lastPt = pts[pts.length - 1];
                ctx.lineTo(lastPt.x, lastPt.y);
                ctx.lineWidth = r.depth === 0 ? 0.7 : (r.depth === 1 ? 0.9 : 1.15);
                ctx.strokeStyle = Qt.rgba(baseCol.r, baseCol.g, baseCol.b, a * 0.34);
                ctx.stroke();

                // 2. Comprimento acumulado para distribuir os glifos estilo Matrix igualmente ao longo da corda
                const cum = [0];
                let totalLen = 0;
                for (let k = 1; k < pts.length; k++) {
                    const dx = pts[k].x - pts[k - 1].x;
                    const dy = pts[k].y - pts[k - 1].y;
                    totalLen += Math.sqrt(dx * dx + dy * dy);
                    cum.push(totalLen);
                }
                if (totalLen < 10) continue;

                ctx.font = r.glyphPx + "px \"" + Theme.monoFamily + "\"";
                const gCount = r.glyphs.length;
                for (let g = 0; g < gCount; g++) {
                    // Posição normalizada que flui devagar ao longo do cabo
                    let u = (g / gCount + r.flowOffset) % 1.0;
                    const sTarget = u * totalLen;
                    let seg = 0;
                    while (seg < cum.length - 2 && cum[seg + 1] < sTarget) seg++;
                    const segD = Math.max(0.001, cum[seg + 1] - cum[seg]);
                    const localT = (sTarget - cum[seg]) / segD;
                    const gx = pts[seg].x + (pts[seg + 1].x - pts[seg].x) * localT;
                    const gy = pts[seg].y + (pts[seg + 1].y - pts[seg].y) * localT;

                    // Fade suave nas pontas e destaque leve no "pulso" de dados
                    const edgeFade = Math.min(1, u * 10, (1 - u) * 10);
                    const pulseDist = Math.abs(u - ((r.flowOffset * 2.3) % 1.0));
                    const boost = pulseDist < 0.08 ? (1 - pulseDist / 0.08) * 0.45 : 0;
                    const ga = Math.min(0.95, (a * 0.85 + boost) * edgeFade);
                    if (ga < 0.04) continue;

                    ctx.fillStyle = Qt.rgba(baseCol.r, baseCol.g, baseCol.b, ga);
                    ctx.fillText(r.glyphs[g], gx, gy);
                }

                // 3. Conector suave e anel discreto ao encaixar no olho
                if (r.isEye) {
                    ctx.beginPath();
                    ctx.arc(lastPt.x, lastPt.y, r.state === "connected" ? 3.0 : 2.2, 0, Math.PI * 2);
                    ctx.fillStyle = Qt.rgba(baseCol.r, baseCol.g, baseCol.b, 0.85);
                    ctx.fill();

                    if (r.spark > 0.04) {
                        const sr = 5 + (1 - r.spark) * 14;
                        ctx.beginPath();
                        ctx.arc(lastPt.x, lastPt.y, sr, 0, Math.PI * 2);
                        ctx.lineWidth = 1.2;
                        ctx.strokeStyle = Qt.rgba(baseCol.r, baseCol.g, baseCol.b, r.spark * 0.7);
                        ctx.stroke();
                    }
                }
            }
        }
    }
}
