#!/usr/bin/env python3
"""Compara resultados de benchris (results.json de Windows y/o Linux).

Uso:
  python3 tools/compare.py A/results.json B/results.json [--md reporte.md] [--csv merged.csv]
  python3 tools/compare.py results/            # toma la corrida mas reciente de cada OS

Para cada metrica (categoria/test/target; en apps se empareja por 'group', p.ej. daw = Ableton vs Bitwig)
muestra mediana, media, desvio, CV y n de cada corrida, la diferencia % de B respecto de A, quien gana,
y un test t de Welch (p de dos colas). Con n chico (<5) el p es orientativo.
Sin dependencias externas.
"""
import argparse, csv, glob, json, math, os, statistics, sys


def load(path):
    with open(path, encoding="utf-8-sig") as f:
        d = json.load(f)
    d["_path"] = path
    return d


def latest_per_os(folder):
    runs = {}
    for p in sorted(glob.glob(os.path.join(folder, "*", "results.json"))):
        osn = os.path.basename(os.path.dirname(p)).split("_")[0]
        runs[osn] = p  # orden alfabetico = cronologico por timestamp
    return [runs[k] for k in sorted(runs, key=lambda k: k != "windows")]


# ---- t de Welch y p via beta incompleta regularizada (Numerical Recipes)
def _betacf(a, b, x):
    qab, qap, qam = a + b, a + 1, a - 1
    c, d = 1.0, 1 - qab * x / qap
    d = 1 / (d if abs(d) > 1e-30 else 1e-30)
    h = d
    for m in range(1, 200):
        m2 = 2 * m
        aa = m * (b - m) * x / ((qam + m2) * (a + m2))
        d = 1 + aa * d; d = 1 / (d if abs(d) > 1e-30 else 1e-30)
        c = 1 + aa / c; c = c if abs(c) > 1e-30 else 1e-30
        h *= d * c
        aa = -(a + m) * (qab + m) * x / ((a + m2) * (qap + m2))
        d = 1 + aa * d; d = 1 / (d if abs(d) > 1e-30 else 1e-30)
        c = 1 + aa / c; c = c if abs(c) > 1e-30 else 1e-30
        de = d * c
        h *= de
        if abs(de - 1) < 3e-12:
            break
    return h


def betai(a, b, x):
    if x <= 0:
        return 0.0
    if x >= 1:
        return 1.0
    bt = math.exp(math.lgamma(a + b) - math.lgamma(a) - math.lgamma(b) + a * math.log(x) + b * math.log(1 - x))
    if x < (a + 1) / (a + b + 2):
        return bt * _betacf(a, b, x) / a
    return 1 - bt * _betacf(b, a, 1 - x) / b


def welch(a, b):
    if len(a) < 2 or len(b) < 2:
        return None, None
    va, vb = statistics.variance(a) / len(a), statistics.variance(b) / len(b)
    if va + vb == 0:
        return None, None
    t = (statistics.mean(b) - statistics.mean(a)) / math.sqrt(va + vb)
    df = (va + vb) ** 2 / ((va ** 2) / (len(a) - 1) + (vb ** 2) / (len(b) - 1))
    p = betai(df / 2, 0.5, df / (df + t * t))
    return t, p


def st(v):
    if not v:
        return None
    m = statistics.mean(v)
    sd = statistics.stdev(v) if len(v) > 1 else 0.0
    return {"n": len(v), "median": statistics.median(v), "mean": m, "stdev": sd, "cv": 100 * sd / m if m else 0.0}


def collect(run):
    out, meta = {}, {}
    for s in run["samples"]:
        if s["category"] not in ("disk", "app") or s.get("warmup") or s.get("value") is None:
            continue
        key = (s["category"], s["test"], s.get("group") or s["target"])
        out.setdefault(key, []).append(float(s["value"]))
        meta[key] = (s["unit"], s["higher_is_better"], s["target"])
    first = {}
    for s in run["samples"]:  # primer arranque (warmup) por separado: suele ser lo que el usuario siente
        if s["category"] == "app" and s.get("warmup") and s["test"] == "launch_ready" and s.get("value") is not None:
            key = ("app", "launch_first", s.get("group") or s["target"])
            first[key] = [float(s["value"])]
            meta[key] = ("s", False, s["target"])
    out.update(first)
    return out, meta


def name(run):
    sy = run["system"]
    return f"{run['os']} ({sy.get('os_name', '')})"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("inputs", nargs="+", help="results.json (A y B) o una carpeta results/")
    ap.add_argument("--md", help="guardar reporte markdown")
    ap.add_argument("--csv", help="guardar tabla comparativa CSV")
    a = ap.parse_args()
    paths = latest_per_os(a.inputs[0]) if len(a.inputs) == 1 and os.path.isdir(a.inputs[0]) else a.inputs
    runs = [load(p) for p in paths]
    if not runs:
        sys.exit("No hay resultados.")
    A = runs[0]
    B = runs[1] if len(runs) > 1 else None
    ca, ma = collect(A)
    cb, mb = collect(B) if B else ({}, {})
    meta = {**mb, **ma}
    keys = sorted(set(ca) | set(cb))

    lines = []
    lines.append(f"# benchris: {name(A)}" + (f" vs {name(B)}" if B else ""))
    lines.append("")
    for r, lab in ((A, "A"), (B, "B")):
        if not r:
            continue
        sy = r["system"]
        lines.append(f"- **{lab}** `{r['_path']}`: {sy.get('os_name')} | {sy.get('kernel')} | {sy.get('cpu_model')} | "
                     f"{sy.get('ram_gb')} GB | energia: {sy.get('power_profile') or sy.get('cpu_governor')} | {r['started_at']}")
        for d in sy.get("disks", []):
            lines.append(f"  - disco `{d.get('label')}`: {d.get('path')} {d.get('model', '')} {d.get('fs', '')} {d.get('media', '')} {d.get('mount_options', '')[:60]}")
    lines.append("")
    lines.append("Δ% = (B − A) / A sobre medianas. 'Gana' tiene en cuenta si mas alto es mejor. p = Welch t de dos colas (p<0.05 ⇒ diferencia probablemente real).")
    lines.append("")
    hdr = ["categoria", "test", "target", "unidad", "A mediana", "A CV%", "A n", "B mediana", "B CV%", "B n", "Δ%", "gana", "p"]
    lines.append("| " + " | ".join(hdr) + " |")
    lines.append("|" + "---|" * len(hdr))
    rows = []
    for k in keys:
        unit, hib, _ = meta[k]
        sa, sb = st(ca.get(k, [])), st(cb.get(k, []))
        delta = win = p = None
        if sa and sb and sa["median"]:
            delta = 100 * (sb["median"] - sa["median"]) / sa["median"]
            better_b = (sb["median"] > sa["median"]) == bool(hib)
            win = "B" if better_b else "A"
            if abs(delta) < 1:
                win = "="
            _, p = welch(ca[k], cb[k])
        f = lambda x, d=3: "" if x is None else f"{x:.{d}f}"
        row = [k[0], k[1], k[2], unit,
               f(sa and sa["median"]), f(sa and sa["cv"], 1), sa["n"] if sa else "",
               f(sb and sb["median"]), f(sb and sb["cv"], 1), sb["n"] if sb else "",
               "" if delta is None else f"{delta:+.1f}", win or "", "" if p is None else f"{p:.3f}"]
        rows.append(row)
        lines.append("| " + " | ".join(str(x) for x in row) + " |")
    if B:
        wins = sum(1 for r in rows if r[11] == "A"), sum(1 for r in rows if r[11] == "B")
        sig = [r for r in rows if r[12] and float(r[12]) < 0.05]
        lines.append("")
        lines.append(f"**Resumen:** A gana {wins[0]} metricas, B gana {wins[1]}; {len(sig)} diferencias con p<0.05.")
        lines.append("Nota: en apps, 'daw' empareja Ableton (Windows) con Bitwig (Linux): son programas distintos, compara experiencia, no el SO puro.")
    text = "\n".join(lines)
    print(text)
    if a.md:
        with open(a.md, "w", encoding="utf-8") as f:
            f.write(text + "\n")
    if a.csv:
        with open(a.csv, "w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            w.writerow(hdr)
            w.writerows(rows)
    return 0


if __name__ == "__main__":
    sys.exit(main())
