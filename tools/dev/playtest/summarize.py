#!/usr/bin/env python3
"""Summaries of playtest CSVs (docs/dev/BALANCE.md): one line per cell and
day, then per-cell totals. Usage: summarize.py file.csv [file2.csv ...]"""
import csv
import sys
from collections import OrderedDict


def f(x, d=0.0):
    try:
        return float(x)
    except (TypeError, ValueError):
        return d


def main(paths):
    rows = []
    for p in paths:
        with open(p) as fh:
            rows += list(csv.DictReader(fh))
    cells = OrderedDict()
    for r in rows:
        key = (r["place"], r["type"], r["crew"], r["skill"], r["seed"])
        cells.setdefault(key, []).append(r)
    print("| place | type | crew | skill | seed | days | groups | walk-outs | walk-out share | sat | rating end | best | income/day | cash end | dishes/min | idle | bottleneck (most) |")
    print("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
    for key, rs in cells.items():
        g = sum(int(r["groups_served"]) for r in rs)
        lost = sum(int(r["walkouts"]) for r in rs)
        sat = sum(f(r["satisfaction"]) for r in rs) / len(rs)
        best = max(f(r["rating_after"]) for r in rs)
        inc = sum(f(r["income"]) for r in rs) / len(rs)
        dpm = sum(f(r["dishes_per_min"]) for r in rs) / len(rs)
        idle = sum(f(r["idle_share"]) for r in rs) / len(rs)
        necks = {}
        for r in rs:
            n = r["bottleneck"].split("(")[0]
            if n:
                necks[n] = necks.get(n, 0) + 1
        neck = max(necks, key=necks.get) if necks else ""
        print("| %s | %s | %s | %s | %s | %d | %d | %d | %.0f%% | %.2f | %.2f | %.2f | $%.0f | $%.0f | %.2f | %.0f%% | %s |" % (
            key[0], key[1], key[2], key[3], key[4], len(rs), g, lost, 100.0 * lost / max(g + lost, 1), sat,
            f(rs[-1]["rating_after"]), best, inc, f(rs[-1]["cash"]), dpm, idle * 100, neck))


if __name__ == "__main__":
    main(sys.argv[1:])
