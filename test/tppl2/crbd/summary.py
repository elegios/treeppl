#!/usr/bin/env python3
"""Summarises `results/raw.csv` from `bench.py` as markdown tables.

Usage: summary.py [raw.csv]
"""
import csv
import json
import os
import statistics
import sys
from collections import defaultdict

here = os.path.dirname(os.path.abspath(__file__))
path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "results", "raw.csv")
rows = list(csv.DictReader(open(path)))


def num(row, key):
    return float(row[key]) if row[key] != "" else None


def group(phase):
    res = defaultdict(list)
    for r in rows:
        if r["phase"] == phase:
            res[(r["compiler"], r["config"], r["global_prob"])].append(r)
    return res


def med_range(xs):
    return f"{statistics.median(xs):.2f} ({min(xs):.2f}–{max(xs):.2f})"


def mean_se(xs):
    se = statistics.stdev(xs) / len(xs) ** 0.5 if len(xs) > 1 else float("nan")
    return statistics.mean(xs), se


times = group("time")
stats = group("stats")

# The posterior according to each configuration. For tpplc2 the timed
# runs also report means; for tpplc they come from separate runs.
posterior = {}
for key, rs in list(times.items()) + list(stats.items()):
    if rs[0]["mean0"] == "":
        continue
    posterior[key] = (
        mean_se([num(r, "mean0") for r in rs]),
        mean_se([num(r, "mean1") for r in rs]),
        statistics.mean([num(r, "accept_rate") for r in rs]) if rs[0]["accept_rate"] != "" else None,
    )

def model_of(config):
    return "aligned" if config.startswith(("aligned", "pick")) else "base"


# Each configuration is compared with `tpplc` on the same model with
# the same global probability. NOTE: "Moved" is not the same measure
# for the two compilers. For tpplc it is how often the returned value
# (lambda, mu) changed between consecutive samples; for tpplc2 it is
# how often a proposal was accepted. They differ when an accepted
# proposal leaves lambda and mu as they were, which is most proposals
# in the aligned model.
print("## Posterior\n")
print("| Compiler | Configuration | Global prob. | lambda (mean ± s.e.) | mu (mean ± s.e.) | Moved | Compared with tpplc (same model and global prob.) |")
print("|---|---|---|---|---|---|---|")
for key in sorted(posterior):
    (m0, s0), (m1, s1), acc = posterior[key]
    ref = posterior.get(("tpplc", model_of(key[1]), key[2]))
    if key[0] == "tpplc" or ref is None:
        verdict = ""
    else:
        (r0, rs0), (r1, rs1), _ = ref
        d0 = abs(m0 - r0) / (s0 ** 2 + rs0 ** 2) ** 0.5
        d1 = abs(m1 - r1) / (s1 ** 2 + rs1 ** 2) ** 0.5
        if m0 == r0 and m1 == r1:
            verdict = "identical"
        else:
            verdict = f"{'within' if max(d0, d1) <= 3 else 'OUTSIDE'} 3 s.e. ({d0:.1f}, {d1:.1f})"
    acc_s = f"{100 * acc:.1f}%" if acc is not None else ""
    print(f"| {key[0]} | {key[1]} | {key[2]} | {m0:.5f} ± {s0:.5f} | {m1:.5f} ± {s1:.5f} | {acc_s} | {verdict} |")

print("\n## Time\n")
print("| Compiler | Configuration | Global prob. | Wall time, s: median (range) | Initialization, ms: median | Inference, µs/iteration: median | Relative to tpplc |")
print("|---|---|---|---|---|---|---|")
per_iter = {}
for key in sorted(times):
    rs = times[key]
    its = num(rs[0], "iterations")
    # For tpplc `infer_ms` includes initialization, and `init_ms` is a
    # separate process (which also includes startup and reading data)
    if key[0] == "tpplc":
        infer = [(num(r, "wall_s") * 1000 - num(r, "init_ms")) * 1000 / its for r in rs]
    else:
        infer = [num(r, "infer_ms") * 1000 / its for r in rs]
    per_iter[key] = statistics.median(infer)
for key in sorted(times):
    rs = times[key]
    model = model_of(key[1])
    base = per_iter.get(("tpplc", model, key[2]))
    rel = f"{per_iter[key] / base:.2f}× ({model})" if base else ""
    print(f"| {key[0]} | {key[1]} | {key[2]} | {med_range([num(r, 'wall_s') for r in rs])} | "
          f"{statistics.median([num(r, 'init_ms') for r in rs]):.1f} | {per_iter[key]:.1f} | {rel} |")

print("\n## Events per iteration (tpplc2, seed 1)\n")
counts = group("count")
kinds = ["createAligned", "updateAligned", "createUnaligned", "updateUnaligned",
         "createObserve", "updateObserve", "deleteObserve",
         "createWeight", "updateWeight", "deleteWeight", "aborts"]
print("| Configuration | Global prob. | " + " | ".join(kinds) + " | Total | µs per event |")
print("|---|---|" + "---|" * (len(kinds) + 2))
for key in sorted(counts):
    r = counts[key][0]
    c = json.loads(r["extra"])
    its = num(r, "iterations")
    total = sum(v for k, v in c.items() if k != "aborts") / its
    cost = f"{per_iter[key] / total:.2f}" if key in per_iter and total > 0 else ""
    print(f"| {key[1]} | {key[2]} | " + " | ".join(f"{c.get(k, 0) / its:.2f}" for k in kinds) + f" | {total:.1f} | {cost} |")

print("\n## Compile time, s (median)\n")
print("| Compiler | Configuration | Seconds |")
print("|---|---|---|")
comp = defaultdict(list)
for r in rows:
    if r["phase"] == "compile":
        comp[(r["compiler"], r["config"])].append(num(r, "wall_s"))
for key in sorted(comp):
    print(f"| {key[0]} | {key[1]} | {statistics.median(comp[key]):.1f} |")
