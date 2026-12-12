#!/usr/bin/env python3
"""benchris - benchmark de Ubuntu/Linux (solo libreria estandar de Python 3.8+).

Mide:
  * Discos: escritura/lectura secuencial (O_DIRECT, sin cache), lectura aleatoria 4K (IOPS),
    archivos chicos (crear+fsync / leer / borrar) y guardado simulado (temp + fsync + rename).
  * Apps: tiempo hasta ventana visible y hasta "lista" (CPU estabilizada), cierre y
    guardado opcional via Ctrl+S (xdotool, solo X11/XWayland).

Salida: results/<os>_<host>_<fecha>/results.json + samples.csv (formato comun con Windows).
Uso:  python3 linux/bench_linux.py [--config linux/config.json] [--quick] [--only disk|apps] [--yes]
"""
import argparse, csv, datetime, json, mmap, os, platform, random, re, shutil, signal, socket
import statistics, subprocess, sys, threading, time, uuid

SCHEMA_VERSION = 1
HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
CLK = os.sysconf("SC_CLK_TCK")


# ----------------------------------------------------------------------------- progreso / ETA
def fmt_dur(s):
    s = max(0, int(round(s)))
    h, r = divmod(s, 3600)
    m, s = divmod(r, 60)
    return f"{h:d}:{m:02d}:{s:02d}" if h else f"{m:02d}:{s:02d}"


class Progress:
    """Barra con ETA. Cada paso tiene un 'kind' y una estimacion en segundos.
    La ETA se recalibra con la razon real/estimado observada por tipo de paso."""

    def __init__(self, steps):
        self.steps = steps  # list of dict(kind, est, label)
        self.i = 0
        self.t0 = time.monotonic()
        self.cur_t0 = self.t0
        self.ratios = {}  # kind -> [actual/est]
        self.done_est = 0.0
        self.done_act = 0.0
        self.tty = sys.stderr.isatty()
        self.lock = threading.Lock()
        self.stop = threading.Event()
        self.msg = ""
        if self.tty:
            threading.Thread(target=self._ticker, daemon=True).start()

    def _ratio(self, kind):
        r = self.ratios.get(kind)
        if r:
            return statistics.mean(r)
        return (self.done_act / self.done_est) if self.done_est > 0 else 1.0

    def eta(self):
        now = time.monotonic()
        rem = 0.0
        if self.i < len(self.steps):
            st = self.steps[self.i]
            rem += max(0.0, st["est"] * self._ratio(st["kind"]) - (now - self.cur_t0))
        for st in self.steps[self.i + 1:]:
            rem += st["est"] * self._ratio(st["kind"])
        return rem

    def begin(self, msg=""):
        with self.lock:
            self.cur_t0 = time.monotonic()
            self.msg = msg or self.steps[self.i]["label"]
        self.render(newline=not self.tty)

    def end(self):
        with self.lock:
            st = self.steps[self.i]
            act = time.monotonic() - self.cur_t0
            if st["est"] > 0:
                self.ratios.setdefault(st["kind"], []).append(act / st["est"])
                self.done_est += st["est"]
                self.done_act += act
            self.i += 1
        if not self.tty:
            self.render(newline=True)

    def note(self, msg):
        with self.lock:
            self.msg = msg

    def render(self, newline=False):
        with self.lock:
            n = len(self.steps)
            eta = self.eta()
            elapsed = time.monotonic() - self.t0
            total = elapsed + eta
            pct = 100.0 * elapsed / total if total > 0 else 100.0
            if self.i >= n:
                pct = 100.0
            width = 28
            fill = int(width * pct / 100)
            fin = (datetime.datetime.now() + datetime.timedelta(seconds=eta)).strftime("%H:%M")
            line = (f"[{'#' * fill}{'-' * (width - fill)}] {pct:5.1f}% | paso {min(self.i + 1, n)}/{n} | "
                    f"{fmt_dur(elapsed)} transcurrido | ETA {fmt_dur(eta)} (fin ~{fin}) | {self.msg}")
            cols = shutil.get_terminal_size((140, 20)).columns
            if self.tty and not newline:
                sys.stderr.write("\r" + line[:cols - 1].ljust(cols - 1))
            else:
                sys.stderr.write(line + "\n")
            sys.stderr.flush()

    def _ticker(self):
        while not self.stop.wait(1.0):
            self.render()

    def close(self):
        self.stop.set()
        self.render()
        sys.stderr.write("\n")


def log(msg):
    sys.stderr.write("\r" + " " * (shutil.get_terminal_size((140, 20)).columns - 1) + "\r" + msg + "\n")
    sys.stderr.flush()


# ----------------------------------------------------------------------------- utilidades
def run(cmd, timeout=10):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout).stdout.strip()
    except Exception:
        return ""


def read(path, default=""):
    try:
        with open(path) as f:
            return f.read().strip()
    except Exception:
        return default


def expand(s):
    return os.path.expandvars(os.path.expanduser(s))


def stats(values):
    v = [x for x in values if x is not None]
    if not v:
        return {}
    s = sorted(v)
    n = len(s)
    mean = statistics.mean(s)
    sd = statistics.stdev(s) if n > 1 else 0.0
    p95 = s[min(n - 1, int(round(0.95 * (n - 1))))]
    return {"n": n, "mean": mean, "median": statistics.median(s), "stdev": sd, "min": s[0], "max": s[-1],
            "p95": p95, "cv_pct": (100 * sd / mean) if mean else 0.0}


# ----------------------------------------------------------------------------- metadata
def disk_info(path):
    info = {"path": path}
    src = run(["findmnt", "-no", "SOURCE,FSTYPE,OPTIONS", "-T", path]).split()
    if src:
        info["device"] = src[0]
        info["fs"] = src[1] if len(src) > 1 else ""
        info["mount_options"] = src[2] if len(src) > 2 else ""
        # subir hasta el disco fisico (atraviesa particion, dm-crypt/BitLocker, LVM)
        dev = src[0]
        for line in run(["lsblk", "-nsro", "NAME,TYPE", src[0]]).splitlines():
            parts = line.split()
            if len(parts) == 2 and parts[1] == "disk":
                dev = "/dev/" + parts[0]
                break
        info["disk_device"] = dev
        out = run(["lsblk", "-dno", "MODEL,ROTA,TRAN,SIZE", "-P", dev])
        for k, v in re.findall(r'(\w+)="([^"]*)"', out):
            info[k.lower()] = v.strip()
        if "rota" in info:
            info["media"] = "HDD" if info["rota"] == "1" else "SSD"
    try:
        du = shutil.disk_usage(path)
        info["total_gb"] = round(du.total / 1e9, 1)
        info["free_gb"] = round(du.free / 1e9, 1)
    except Exception:
        pass
    return info


def system_info(cfg):
    osr = {}
    for line in read("/etc/os-release").splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            osr[k] = v.strip('"')
    cpu = ""
    for line in read("/proc/cpuinfo").splitlines():
        if line.startswith("model name"):
            cpu = line.split(":", 1)[1].strip()
            break
    mem_kb = 0
    for line in read("/proc/meminfo").splitlines():
        if line.startswith("MemTotal"):
            mem_kb = int(line.split()[1])
    gov = read("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor", "n/a")
    epp = read("/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference", "n/a")
    disks = []
    for d in cfg.get("disks", []):
        p = expand(d["path"])
        os.makedirs(p, exist_ok=True)
        di = disk_info(p)
        di["label"] = d["label"]
        disks.append(di)
    return {
        "hostname": socket.gethostname(),
        "os_family": "linux",
        "os_name": osr.get("PRETTY_NAME", platform.system()),
        "kernel": platform.release(),
        "cpu_model": cpu,
        "cpu_logical": os.cpu_count(),
        "ram_gb": round(mem_kb / 1024 / 1024, 1),
        "power_profile": run(["powerprofilesctl", "get"]) or "n/a",
        "cpu_governor": gov,
        "cpu_epp": epp,
        "session_type": os.environ.get("XDG_SESSION_TYPE", ""),
        "desktop": os.environ.get("XDG_CURRENT_DESKTOP", ""),
        "python": platform.python_version(),
        "uptime_s": float(read("/proc/uptime", "0 0").split()[0]),
        "disks": disks,
    }


# ----------------------------------------------------------------------------- disco
class DirectIO:
    """Abre con O_DIRECT si el FS lo soporta; si no, buffered + fsync + fadvise(DONTNEED)."""

    @staticmethod
    def open(path, flags):
        try:
            return os.open(path, flags | os.O_DIRECT, 0o644), "direct"
        except OSError:
            return os.open(path, flags, 0o644), "buffered+fadvise"


def seq_write(path, size_mb, block_kb):
    block = block_kb * 1024
    nblocks = max(1, size_mb * 1024 // block_kb)
    buf = mmap.mmap(-1, block)
    buf.write(os.urandom(block))
    if os.path.exists(path):
        os.remove(path)
    fd, mode = DirectIO.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC)
    t = time.perf_counter()
    try:
        for i in range(nblocks):
            os.pwrite(fd, buf, i * block)
        os.fsync(fd)
    finally:
        os.close(fd)
    dt = time.perf_counter() - t
    return nblocks * block / 1e6 / dt, dt, mode


def _evict(path):
    try:
        fd = os.open(path, os.O_RDONLY)
        os.fsync(fd)
        os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_DONTNEED)
        os.close(fd)
    except OSError:
        pass


def seq_read(path, block_kb):
    block = block_kb * 1024
    size = os.path.getsize(path)
    buf = mmap.mmap(-1, block)
    _evict(path)
    fd, mode = DirectIO.open(path, os.O_RDONLY)
    t = time.perf_counter()
    total = 0
    try:
        off = 0
        while off < size:
            n = os.preadv(fd, [buf], off)
            if n <= 0:
                break
            total += n
            off += n
    finally:
        os.close(fd)
    dt = time.perf_counter() - t
    return total / 1e6 / dt, dt, mode


def rand_read(path, duration_s, seed):
    bs = 4096
    size = os.path.getsize(path)
    nblk = size // bs
    rnd = random.Random(seed)
    buf = mmap.mmap(-1, bs)
    _evict(path)
    fd, mode = DirectIO.open(path, os.O_RDONLY)
    ops = 0
    t = time.perf_counter()
    end = t + duration_s
    # Sin repeticion: en algunos FS/kernels (p.ej. ext4 en kernel 7.x) O_DIRECT cae a buffered y un
    # bloque ya leido sale de la page cache. Leyendo cada bloque una sola vez (y desalojando la cache
    # al agotar la permutacion) toda lectura va al disco, con O_DIRECT real o sin el.
    order = list(range(nblk))
    rnd.shuffle(order)
    k = 0
    try:
        while True:
            if k == nblk:
                os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_DONTNEED)
                rnd.shuffle(order)
                k = 0
            os.preadv(fd, [buf], order[k] * bs)
            k += 1
            ops += 1
            if (ops & 63) == 0 and time.perf_counter() >= end:
                break
    finally:
        os.close(fd)
    dt = time.perf_counter() - t
    return ops / dt, dt * 1000 / ops, mode


def small_files(folder, count, size_kb):
    d = os.path.join(folder, "small")
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)
    data = os.urandom(size_kb * 1024)
    names = [os.path.join(d, f"f{i:05d}.bin") for i in range(count)]
    t = time.perf_counter()
    for n in names:
        fd = os.open(n, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
        os.write(fd, data)
        os.fsync(fd)
        os.close(fd)
    t_create = time.perf_counter() - t
    t = time.perf_counter()
    for n in names:
        with open(n, "rb") as f:
            f.read()
    t_read = time.perf_counter() - t
    t = time.perf_counter()
    for n in names:
        os.remove(n)
    t_del = time.perf_counter() - t
    os.rmdir(d)
    return count / t_create, count / t_read, count / t_del


def save_sim(folder, size_mb):
    """Patron tipico de guardado de una DAW: escribir temporal, fsync, renombrar sobre el destino."""
    target = os.path.join(folder, f"project_{size_mb}MB.sav")
    tmp = target + ".tmp"
    chunk = os.urandom(1024 * 1024)
    if not os.path.exists(target):
        with open(target, "wb") as f:
            f.write(b"0")
    t = time.perf_counter()
    with open(tmp, "wb") as f:
        for _ in range(size_mb):
            f.write(chunk)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, target)
    dfd = os.open(folder, os.O_RDONLY)
    os.fsync(dfd)
    os.close(dfd)
    return time.perf_counter() - t


# ----------------------------------------------------------------------------- apps
def proc_table():
    """pid -> (ppid, starttime_s_since_boot, utime+stime ticks, comm, cmdline)"""
    out = {}
    for pid in os.listdir("/proc"):
        if not pid.isdigit():
            continue
        try:
            with open(f"/proc/{pid}/stat") as f:
                st = f.read()
            rp = st.rindex(")")
            comm = st[st.index("(") + 1:rp]
            fields = st[rp + 2:].split()
            if fields[0] in ("Z", "X"):  # zombies/muertos no cuentan como app viva
                continue
            ppid = int(fields[1])
            cpu = int(fields[11]) + int(fields[12])
            start = int(fields[19]) / CLK
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                cmd = f.read().replace(b"\0", b" ").decode(errors="replace")
            out[int(pid)] = (ppid, start, cpu, comm, cmd)
        except Exception:
            continue
    return out


def uptime():
    return float(read("/proc/uptime", "0").split()[0])


def match_procs(table, root, regex, since):
    pids = set()
    if root:
        kids = {}
        for p, v in table.items():
            kids.setdefault(v[0], []).append(p)
        stack = [root]
        while stack:
            p = stack.pop()
            if p in table:
                pids.add(p)
            stack.extend(kids.get(p, []))
    if regex:
        rx = re.compile(regex, re.I)
        for p, v in table.items():
            if v[1] >= since - 1 and (rx.search(v[3]) or rx.search(v[4])):
                pids.add(p)
    pids.discard(os.getpid())
    return pids


def windows_of(pids, title_rx):
    if not shutil.which("wmctrl") or not os.environ.get("DISPLAY"):
        return None
    out = run(["wmctrl", "-lp"], timeout=3)
    rx = re.compile(title_rx, re.I) if title_rx else None
    for line in out.splitlines():
        parts = line.split(None, 4)
        if len(parts) >= 4 and parts[2].isdigit() and int(parts[2]) in pids:
            title = parts[4] if len(parts) > 4 else ""
            if rx is None or rx.search(title):
                return parts[0]
    return ""


def resolve_cmd(app):
    for cand in app.get("candidates", []):
        c = [expand(x) for x in cand]
        if shutil.which(c[0]) or os.path.exists(c[0]):
            return c
    return None


def app_run(app, prog, warmup):
    """Lanza la app y mide. Devuelve dict de metricas o lanza RuntimeError."""
    cmd = resolve_cmd(app) + [expand(a) for a in app.get("args", [])]
    regex = app.get("process_regex", "")
    thr = app.get("cpu_idle_pct", 10.0)
    settle = app.get("settle_s", 3.0)
    timeout = app.get("timeout_s", 180)
    has_wm = windows_of(set(), None) is not None
    need_window = app.get("wait_window", True) and has_wm

    since = uptime()
    t0 = time.perf_counter()
    p = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    t_window = None
    t_ready = None
    low_since = None
    last_cpu = None
    last_t = None
    wid = None
    pids = set()
    seen = exited_early = False
    while True:
        time.sleep(0.25)
        now = time.perf_counter() - t0
        if now > timeout:
            break
        p.poll()  # cosecha el lanzador si ya termino (si no, queda zombie y parece vivo)
        table = proc_table()
        pids = match_procs(table, p.pid, regex, since)
        if pids:
            seen = True
        elif seen and p.poll() is not None:
            exited_early = True  # la app se cerro sola (o la cerro alguien) antes de estabilizarse
            break
        if need_window and t_window is None:
            w = windows_of(pids, app.get("window_title_regex"))
            if w:
                t_window, wid = now, w
        cpu = sum(table[x][2] for x in pids if x in table) / CLK
        if last_cpu is not None:
            pct = 100.0 * max(0.0, cpu - last_cpu) / (now - last_t)
            prog.note(f"{app['label']}: {now:5.1f}s CPU {pct:5.0f}% ventana={'si' if t_window else 'no'}")
            if (t_window is not None or not need_window) and pids:
                if pct < thr:
                    low_since = low_since if low_since is not None else last_t
                    if now - low_since >= settle:
                        t_ready = low_since
                        break
                else:
                    low_since = None
        last_cpu, last_t = cpu, now
    res = {"window_s": t_window, "ready_s": t_ready, "timed_out": t_ready is None and not exited_early,
           "exited_early": exited_early,
           "window_detection": "wmctrl" if need_window else "none", "pids": len(pids)}
    if t_ready is not None and not need_window:
        res["window_s"] = None

    # guardado opcional (Ctrl+S)
    sv = app.get("save", {})
    if sv.get("enabled") and t_ready is not None and wid and shutil.which("xdotool"):
        f = expand(sv["file"])
        m0 = os.path.getmtime(f) if os.path.exists(f) else 0
        run(["xdotool", "windowactivate", "--sync", str(int(wid, 16))], timeout=5)
        time.sleep(0.5)
        ts = time.perf_counter()
        run(["xdotool", "key", "--clearmodifiers", "ctrl+s"], timeout=5)
        last_change, last_size = None, -1
        while time.perf_counter() - ts < sv.get("timeout_s", 60):
            time.sleep(0.05)
            if os.path.exists(f):
                m, s = os.path.getmtime(f), os.path.getsize(f)
                if m != m0 or s != last_size:
                    if m != m0:
                        last_change = time.perf_counter()
                    m0, last_size = m, s
                if last_change and time.perf_counter() - last_change > 1.0:
                    break
        res["save_s"] = (last_change - ts) if last_change else None

    # cierre
    tc = time.perf_counter()
    if wid:
        run(["wmctrl", "-ic", wid], timeout=3)
    else:
        for x in pids:
            try:
                os.kill(x, signal.SIGTERM)
            except OSError:
                pass
    method = "graceful"
    while time.perf_counter() - tc < app.get("close_timeout_s", 20):
        p.poll()
        alive = [x for x in pids if x != p.pid and read(f"/proc/{x}/stat", "x ) Z").split(")")[-1].split()[:1] not in (["Z"], [])]
        if not alive and p.poll() is not None:
            break
        time.sleep(0.2)
    else:
        method = "kill"
        for x in list(pids) + [p.pid]:
            try:
                os.kill(x, signal.SIGKILL)
            except OSError:
                pass
    try:
        p.wait(timeout=5)
    except Exception:
        pass
    res["close_s"] = time.perf_counter() - tc
    res["close_method"] = method
    return res


# ----------------------------------------------------------------------------- plan
def build_plan(cfg, args):
    it = args.iterations or cfg.get("iterations", 5)
    dk = cfg.get("disk", {})
    if args.quick:
        dk = dict(dk, seq_size_mb=64, random_duration_s=2, small_count=100, save_sizes_mb=[5])
        it = min(it, 2)
    steps = []
    if args.only in (None, "disk"):
        mbps = 150.0  # estimacion inicial conservadora; se recalibra
        for d in cfg.get("disks", []):
            for i in range(1, it + 1):
                lab = d["label"]
                steps.append(dict(kind="seq_write", est=dk["seq_size_mb"] / mbps, label=f"{lab} escritura secuencial #{i}", fn=("seq", d, i)))
                steps.append(dict(kind="seq_read", est=dk["seq_size_mb"] / mbps, label=f"{lab} lectura secuencial #{i}", fn=("seqr", d, i)))
                steps.append(dict(kind="rand_read", est=dk["random_duration_s"] + 0.5, label=f"{lab} lectura aleatoria 4K #{i}", fn=("rand", d, i)))
                steps.append(dict(kind="small", est=dk["small_count"] * 0.01, label=f"{lab} archivos chicos #{i}", fn=("small", d, i)))
                for s in dk["save_sizes_mb"]:
                    steps.append(dict(kind=f"save{s}", est=s / mbps + 0.3, label=f"{lab} guardado simulado {s}MB #{i}", fn=("save", d, i, s)))
    if args.only in (None, "apps"):
        for app in cfg.get("apps", []):
            if not app.get("enabled", True):
                continue
            if not resolve_cmd(app):
                log(f"AVISO: no se encontro '{app['label']}' (candidates). Se omite.")
                continue
            n_it = min(it, 2) if args.quick else it
            for i in range(0, n_it + 1):  # 0 = warmup / primer arranque
                steps.append(dict(kind=f"app_{app['label']}", est=app.get("est_s", 30), label=f"{app['label']} arranque #{i}{' (warmup)' if i == 0 else ''}", fn=("app", app, i)))
    return steps, dk, it


def main():
    ap = argparse.ArgumentParser(description="benchris - benchmark Linux")
    ap.add_argument("--config", default=os.path.join(HERE, "config.json"))
    ap.add_argument("--output-dir", default=os.path.join(REPO, "results"))
    ap.add_argument("--iterations", type=int)
    ap.add_argument("--only", choices=["disk", "apps"])
    ap.add_argument("--quick", action="store_true", help="prueba rapida (tamanos chicos, 2 iteraciones)")
    ap.add_argument("--yes", "-y", action="store_true", help="no pedir confirmacion")
    args = ap.parse_args()

    with open(args.config, encoding="utf-8-sig") as f:
        cfg = json.load(f)
    log("Recolectando informacion del sistema...")
    sysinfo = system_info(cfg)
    steps, dk, it = build_plan(cfg, args)
    if not steps:
        log("Nada que ejecutar.")
        return 1
    est = sum(s["est"] for s in steps)
    log(f"Sistema: {sysinfo['os_name']} | kernel {sysinfo['kernel']} | {sysinfo['cpu_model']} | {sysinfo['ram_gb']} GB | sesion {sysinfo['session_type']}")
    for d in sysinfo["disks"]:
        log(f"  Disco '{d['label']}': {d.get('path')} -> {d.get('device', '?')} {d.get('fs', '?')} {d.get('model', '')} {d.get('media', '')}")
    log(f"Plan: {len(steps)} pasos, {it} iteraciones. Estimacion inicial: {fmt_dur(est)} (se recalibra en vivo).")
    if any(s["fn"][0] == "app" for s in steps) and windows_of(set(), None) is None:
        log("AVISO: sin wmctrl/DISPLAY no se detectan ventanas; 'ready' se mide solo por CPU. Recomendado: sesion Xorg + 'sudo apt install wmctrl xdotool'.")
    if not args.yes:
        try:
            input("Cerra Chrome/Bitwig y otras apps pesadas. Enter para empezar (Ctrl+C cancela)... ")
        except (EOFError, KeyboardInterrupt):
            return 1

    run_id = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    outdir = os.path.join(args.output_dir, f"linux_{sysinfo['hostname']}_{run_id}")
    os.makedirs(outdir, exist_ok=True)
    samples = []
    started = datetime.datetime.now().astimezone().isoformat()

    def add(category, test, target, it_, value, unit, hib, extra=None, warmup=False, group=None):
        samples.append({"category": category, "test": test, "target": target, "group": group or target,
                        "iteration": it_, "warmup": warmup, "value": value, "unit": unit,
                        "higher_is_better": hib, "extra": extra or {}})

    prog = Progress(steps)
    seed = 1234
    try:
        for st in steps:
            prog.begin()
            fn = st["fn"]
            try:
                if fn[0] in ("seq", "seqr", "rand", "small", "save"):
                    d = fn[1]
                    folder = expand(d["path"])
                    os.makedirs(folder, exist_ok=True)
                    big = os.path.join(folder, "bench_seq.bin")
                    lab = d["label"]
                    if fn[0] == "seq":
                        v, dt, mode = seq_write(big, dk["seq_size_mb"], dk["block_kb"])
                        add("disk", "seq_write", lab, fn[2], v, "MB/s", True, {"seconds": dt, "io_mode": mode, "size_mb": dk["seq_size_mb"]})
                    elif fn[0] == "seqr":
                        v, dt, mode = seq_read(big, dk["block_kb"])
                        add("disk", "seq_read", lab, fn[2], v, "MB/s", True, {"seconds": dt, "io_mode": mode})
                    elif fn[0] == "rand":
                        seed += 1
                        v, lat, mode = rand_read(big, dk["random_duration_s"], seed)
                        add("disk", "rand_read_4k", lab, fn[2], v, "IOPS", True, {"avg_latency_ms": lat, "io_mode": mode})
                    elif fn[0] == "small":
                        c, r, dl = small_files(folder, dk["small_count"], dk["small_size_kb"])
                        ex = {"count": dk["small_count"], "size_kb": dk["small_size_kb"]}
                        add("disk", "small_create_fsync", lab, fn[2], c, "files/s", True, ex)
                        add("disk", "small_read_cached", lab, fn[2], r, "files/s", True, ex)
                        add("disk", "small_delete", lab, fn[2], dl, "files/s", True, ex)
                    elif fn[0] == "save":
                        v = save_sim(folder, fn[3])
                        add("disk", f"save_sim_{fn[3]}MB", lab, fn[2], v, "s", False)
                else:
                    app, i = fn[1], fn[2]
                    r = app_run(app, prog, i == 0)
                    lab, grp = app["label"], app.get("group", app["label"])
                    w = i == 0
                    if r.get("exited_early"):
                        log(f"AVISO: {lab} #{i} se cerro antes de estabilizarse (no se cuenta)")
                        r["ready_s"] = None
                    if r["timed_out"]:
                        log(f"AVISO: {lab} #{i} no se estabilizo antes de {app.get('timeout_s', 180)}s")
                    ex = {k: v for k, v in r.items() if k not in ("ready_s", "window_s", "save_s", "close_s")}
                    add("app", "launch_ready", lab, i, r["ready_s"], "s", False, ex, w, grp)
                    if r.get("window_s") is not None:
                        add("app", "launch_window", lab, i, r["window_s"], "s", False, {}, w, grp)
                    add("app", "close", lab, i, r["close_s"], "s", False, {"method": r["close_method"]}, w, grp)
                    if "save_s" in r:
                        add("app", "save_ctrl_s", lab, i, r["save_s"], "s", False, {}, w, grp)
                    time.sleep(app.get("cooldown_s", 3))
            except Exception as e:  # registrar y seguir
                log(f"ERROR en '{st['label']}': {e}")
                samples.append({"category": "error", "test": st["label"], "target": "", "group": "", "iteration": 0,
                                "warmup": False, "value": None, "unit": "", "higher_is_better": None, "extra": {"error": str(e)}})
            prog.end()
    except KeyboardInterrupt:
        log("Interrumpido: se guardan los resultados parciales.")
    finally:
        prog.close()
        for d in cfg.get("disks", []):
            folder = expand(d["path"])
            for fn_ in ("bench_seq.bin",):
                try:
                    os.remove(os.path.join(folder, fn_))
                except OSError:
                    pass
            for f_ in os.listdir(folder) if os.path.isdir(folder) else []:
                if f_.startswith("project_") and (f_.endswith(".sav") or f_.endswith(".tmp")):
                    os.remove(os.path.join(folder, f_))

    # resumen
    groups = {}
    for s in samples:
        if s["category"] in ("disk", "app") and not s["warmup"]:
            groups.setdefault((s["category"], s["test"], s["target"], s["unit"]), []).append(s["value"])
    summary = []
    for (c, t, tg, u), vals in groups.items():
        st_ = stats(vals)
        if st_:
            summary.append(dict(category=c, test=t, target=tg, unit=u, **st_))
    result = {"schema_version": SCHEMA_VERSION, "run_id": str(uuid.uuid4()), "os": "linux",
              "started_at": started, "finished_at": datetime.datetime.now().astimezone().isoformat(),
              "system": sysinfo, "config": {**cfg, "disk": dk, "iterations": it, "quick": args.quick},
              "samples": samples, "summary": summary}
    with open(os.path.join(outdir, "results.json"), "w", encoding="utf-8") as f:
        json.dump(result, f, indent=2, ensure_ascii=False)
    with open(os.path.join(outdir, "samples.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["os", "category", "test", "target", "group", "iteration", "warmup", "value", "unit", "higher_is_better", "extra"])
        for s in samples:
            w.writerow(["linux", s["category"], s["test"], s["target"], s["group"], s["iteration"], s["warmup"],
                        "" if s["value"] is None else f"{s['value']:.6g}", s["unit"], s["higher_is_better"], json.dumps(s["extra"])])

    print(f"\n{'categoria':6} {'test':22} {'target':16} {'unidad':8} {'n':>3} {'media':>10} {'mediana':>10} {'desvio':>9} {'CV%':>6}")
    for r in summary:
        print(f"{r['category']:6} {r['test']:22} {r['target']:16} {r['unit']:8} {r['n']:>3} {r['mean']:>10.3f} {r['median']:>10.3f} {r['stdev']:>9.3f} {r['cv_pct']:>6.1f}")
    print(f"\nResultados: {outdir}\nComparar:   python3 tools/compare.py results/windows_*/results.json {outdir}/results.json")
    return 0


if __name__ == "__main__":
    sys.exit(main())
