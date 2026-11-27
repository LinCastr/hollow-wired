pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Leituras de sistema compartilhadas entre a Dashboard (barrinhas de
// recursos), a aba Performance (gauges) e widgets de desktop.
// Lê diretamente /proc e /sys via FileView (zero fork de bash/awk) e só
// dispara processos externos quando estritamente necessário (df / nvidia-smi
// com a placa já acordada). Só roda enquanto `active` for true.
QtObject {
    id: root

    property bool active: false

    property real cpuUsage: 0      // 0-1
    property real cpuTemp: 0       // °C
    property real gpuUsage: 0      // 0-1
    property real gpuTemp: 0       // °C
    property string gpuName: "GPU"
    property real ramRealGiB: 0
    property real ramCacheGiB: 0
    property real ramUsedGiB: 0
    property real ramTotalGiB: 0
    property real zramUsedGiB: 0
    property real zramTotalGiB: 0
    property real diskUsedGiB: 0
    property real diskTotalGiB: 0

    readonly property real ramRealFrac: ramTotalGiB > 0 ? ramRealGiB / ramTotalGiB : 0
    readonly property real ramCacheFrac: ramTotalGiB > 0 ? ramCacheGiB / ramTotalGiB : 0
    readonly property real ramFrac: ramRealFrac
    readonly property real diskFrac: diskTotalGiB > 0 ? diskUsedGiB / diskTotalGiB : 0

    readonly property real gib: 1024 * 1024 * 1024

    // ---------- Identificação dinâmica de GPU (roda apenas uma vez) ----------
    property bool _gpuNameQueried: false
    property Process gpuNameProc: Process {
        command: ["bash", "-c",
            "name=$(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null | head -1 | sed -E 's/NVIDIA (GeForce )?//; s/ Laptop GPU//; s/ Mobile//; s/ OEM//'); " +
            "if [ -z \"$name\" ]; then name=$(lspci 2>/dev/null | awk -F': ' '/(VGA|3D)/ {print $NF}' | grep -v Intel | head -1 | sed -E 's/.*\\[(.*)\\]/\\1/'); fi; " +
            "if [ -z \"$name\" ]; then name=$(lspci 2>/dev/null | awk -F': ' '/(VGA|3D)/ {print $NF}' | head -1 | sed -E 's/.*\\[(.*)\\]/\\1/'); fi; " +
            "if [ -z \"$name\" ]; then name=\"GPU\"; fi; echo \"$name\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const n = text.trim();
                if (n !== "") root.gpuName = n;
            }
        }
    }

    // ---------- Rede (/proc/net/dev direto) ----------
    property real netDown: 0
    property real netUp: 0
    property var _netPrev: null
    property FileView netFile: FileView {
        path: "/proc/net/dev"
        blockLoading: true
        printErrors: false
        onLoaded: root._parseNet(text())
    }
    function _parseNet(raw) {
        if (!raw) return;
        let rx = 0, tx = 0;
        const lines = raw.split("\n");
        for (let i = 2; i < lines.length; i++) {
            const m = lines[i].trim().split(/[:\s]+/);
            if (m.length < 10 || m[0] === "lo") continue;
            rx += Number(m[1]) || 0;
            tx += Number(m[9]) || 0;
        }
        const now = Date.now();
        if (root._netPrev) {
            const dt = Math.max(0.1, (now - root._netPrev.t) / 1000);
            root.netDown = Math.max(0, (rx - root._netPrev.rx) / dt);
            root.netUp = Math.max(0, (tx - root._netPrev.tx) / dt);
        }
        root._netPrev = { t: now, rx: rx, tx: tx };
    }
    // Nos perfis Leve/Mínimo (Theme.shellAnim !== "completo"), desacelera o
    // polling para reduzir acordadas de CPU em processadores mais antigos.
    readonly property real pollScale: Theme.shellAnim === "off" ? 2.5 : (Theme.shellAnim === "rapido" ? 1.75 : 1.0)

    property Timer netTimer: Timer {
        interval: Math.round(2000 * root.pollScale)
        running: root.active
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.netFile.reload();
            root._parseNet(root.netFile.text());
        }
    }

    // ---------- CPU (/proc/stat + hwmon direto) ----------
    property var _cpuPrev: null
    property FileView statFile: FileView {
        path: "/proc/stat"
        blockLoading: true
        printErrors: false
        onLoaded: root._parseCpu(text())
    }
    property string tempPath: ""
    property FileView tempFile: FileView {
        path: root.tempPath
        blockLoading: true
        printErrors: false
        onLoaded: {
            const v = parseInt(text());
            if (v > 0) root.cpuTemp = v / 1000;
        }
    }
    property Process tempFind: Process {
        running: true
        command: ["sh", "-c", "for d in /sys/class/hwmon/hwmon*; do case $(cat $d/name 2>/dev/null) in "
            + "coretemp|k10temp|zenpower|cpu_thermal) echo $d/temp1_input; exit;; esac; done"]
        stdout: StdioCollector { onStreamFinished: root.tempPath = text.trim() }
    }
    function _parseCpu(raw) {
        if (!raw) return;
        const f = ((raw.split("\n")[0] || "").trim().split(/\s+/).slice(1)).map(Number);
        if (f.length >= 7) {
            const total = f[0] + f[1] + f[2] + f[3] + f[4] + f[5] + f[6];
            const idle = f[3] + f[4];
            if (root._cpuPrev) {
                const dt = total - root._cpuPrev.t;
                const di = idle - root._cpuPrev.i;
                if (dt > 0) root.cpuUsage = Math.max(0, Math.min(1, (dt - di) / dt));
            }
            root._cpuPrev = { t: total, i: idle };
        }
    }
    property Timer cpuTimer: Timer {
        interval: Math.round(2500 * root.pollScale)
        running: root.active
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.statFile.reload();
            root._parseCpu(root.statFile.text());
            if (root.tempPath !== "") {
                root.tempFile.reload();
                const v = parseInt(root.tempFile.text());
                if (v > 0) root.cpuTemp = v / 1000;
            }
            if (!root._gpuNameQueried) {
                root._gpuNameQueried = true;
                root.gpuNameProc.running = true;
            }
        }
    }

    // ---------- GPU: lê runtime_status direto via sysfs; só chama nvidia-smi se ativa ----------
    property string nvStatusPath: ""
    property Process nvFind: Process {
        running: true
        command: ["sh", "-c", "ls /sys/bus/pci/drivers/nvidia/0000:*/power/runtime_status 2>/dev/null | head -1"]
        stdout: StdioCollector { onStreamFinished: root.nvStatusPath = text.trim() }
    }
    property FileView nvStatusFile: FileView {
        path: root.nvStatusPath
        blockLoading: true
        printErrors: false
    }
    property Timer gpuTimer: Timer {
        interval: Math.round(3000 * root.pollScale)
        running: root.active && root.nvStatusPath !== ""
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.nvStatusFile.reload();
            const st = (root.nvStatusFile.text() || "").trim();
            if (st === "active") {
                if (!root.gpuProc.running) root.gpuProc.running = true;
            } else {
                root.gpuUsage = 0;
                root.gpuTemp = 0;
            }
        }
    }
    property Process gpuProc: Process {
        command: ["nvidia-smi", "--query-gpu=utilization.gpu,temperature.gpu", "--format=csv,noheader,nounits"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split(",").map(s => s.trim());
                if (parts.length >= 2) {
                    root.gpuUsage = (parseFloat(parts[0]) || 0) / 100;
                    root.gpuTemp = parseFloat(parts[1]) || 0;
                }
            }
        }
    }

    // ---------- RAM + zram (direto de /proc/meminfo e /sys/block/zram0, zero fork) ----------
    property FileView memFile: FileView {
        path: "/proc/meminfo"
        blockLoading: true
        printErrors: false
        onLoaded: root._parseMem(text())
    }
    property FileView zramStatFile: FileView {
        path: "/sys/block/zram0/mm_stat"
        blockLoading: true
        printErrors: false
        onLoaded: root._parseZram()
    }
    property FileView zramSizeFile: FileView {
        path: "/sys/block/zram0/disksize"
        blockLoading: true
        printErrors: false
        onLoaded: root._parseZram()
    }
    function _parseMem(raw) {
        if (!raw) return;
        let tot = 0, avail = 0, shmem = 0, cached = 0, buf = 0, srec = 0;
        for (const line of raw.split("\n")) {
            if (line.startsWith("MemTotal:")) tot = parseInt(line.split(/\s+/)[1]) || 0;
            else if (line.startsWith("MemAvailable:")) avail = parseInt(line.split(/\s+/)[1]) || 0;
            else if (line.startsWith("Shmem:")) shmem = parseInt(line.split(/\s+/)[1]) || 0;
            else if (line.startsWith("Cached:")) cached = parseInt(line.split(/\s+/)[1]) || 0;
            else if (line.startsWith("Buffers:")) buf = parseInt(line.split(/\s+/)[1]) || 0;
            else if (line.startsWith("SReclaimable:")) srec = parseInt(line.split(/\s+/)[1]) || 0;
        }
        if (tot > 0) {
            const realBytes = Math.max(0, tot - avail) * 1024;
            const cacheBytes = Math.max(0, cached - shmem + buf + srec) * 1024;
            const totalBytes = tot * 1024;
            root.ramRealGiB = realBytes / root.gib;
            root.ramTotalGiB = totalBytes / root.gib;
            root.ramCacheGiB = cacheBytes / root.gib;
            root.ramUsedGiB = root.ramRealGiB;
        }
    }
    function _parseZram() {
        const st = (root.zramStatFile.text() || "").trim().split(/\s+/);
        const diskBytes = parseFloat((root.zramSizeFile.text() || "").trim()) || 0;
        if (st.length >= 1) {
            const origBytes = parseFloat(st[0]) || 0;
            root.zramUsedGiB = origBytes / root.gib;
        }
        if (diskBytes > 0) root.zramTotalGiB = diskBytes / root.gib;
    }
    property Timer ramTimer: Timer {
        interval: Math.round(4000 * root.pollScale)
        running: root.active
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.memFile.reload();
            root._parseMem(root.memFile.text());
            root.zramStatFile.reload();
            root._parseZram();
        }
    }

    // ---------- Disco (/) ----------
    property Timer diskTimer: Timer {
        interval: 30000
        running: root.active
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!root.diskProc.running) root.diskProc.running = true
    }
    property Process diskProc: Process {
        command: ["sh", "-c", "LC_ALL=C df -B1 / | tail -1 | awk '{print $3, $2}'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split(/\s+/);
                if (parts.length >= 2) {
                    root.diskUsedGiB = (parseFloat(parts[0]) || 0) / root.gib;
                    root.diskTotalGiB = (parseFloat(parts[1]) || 0) / root.gib;
                }
            }
        }
    }
}
