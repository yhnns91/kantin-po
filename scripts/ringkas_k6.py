"""Membaca results/summary_replika*.json lalu membuat tabel perbandingan untuk README.

Pakai:  python scripts/ringkas_k6.py
Hasil:  tabel dicetak ke layar dan disimpan ke results/tabel_k6.md
"""
import glob
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RESULTS = os.path.join(ROOT, "results")

rows = []
for path in glob.glob(os.path.join(RESULTS, "summary_replika*.json")):
    n = int(re.search(r"replika(\d+)", path).group(1))
    m = json.load(open(path, encoding="utf-8"))["metrics"]
    dur, reqs, failed = m["http_req_duration"], m["http_reqs"], m["http_req_failed"]
    rows.append({
        "n": n,
        "total": reqs["count"],
        "rps": reqs["rate"],
        "avg": dur["avg"],
        "p95": dur["p(95)"],
        "err": failed.get("value", failed.get("rate", 0)) * 100,
        "vus": m.get("vus_max", {}).get("value", m.get("vus_max", {}).get("max", "-")),
    })

if not rows:
    raise SystemExit("Belum ada file results/summary_replika*.json. Jalankan dulu: bash scripts/uji_k6.sh 1")

rows.sort(key=lambda r: r["n"])
base = rows[0]["rps"]
lines = [
    "| Replika backend | VU puncak | Total request | RPS (req/s) | Avg (ms) | p(95) (ms) | Error (%) | p95 < 300 ms | Error < 1% | Kenaikan RPS vs 1 replika |",
    "|---|---|---|---|---|---|---|---|---|---|",
]
for r in rows:
    lines.append(
        f"| {r['n']} | {r['vus']} | {r['total']:,} | {r['rps']:.2f} | {r['avg']:.2f} | {r['p95']:.2f} | "
        f"{r['err']:.2f} | {'LULUS' if r['p95'] < 300 else 'GAGAL'} | {'LULUS' if r['err'] < 1 else 'GAGAL'} | "
        f"{r['rps'] / base:.2f}x |"
    )
table = "\n".join(lines)
print(table)
with open(os.path.join(RESULTS, "tabel_k6.md"), "w", encoding="utf-8") as f:
    f.write(table + "\n")
print("\nTabel disimpan ke results/tabel_k6.md")
