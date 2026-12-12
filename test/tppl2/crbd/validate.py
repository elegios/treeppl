#!/usr/bin/env python3
"""Checks that the kernels agree on the posterior. One process at a time.

Part 1 ("small"): every kernel on a subtree with four leaves, where the
chains mix quickly, against the analytical model.
Part 2 ("full"): longer runs of the aligned model on the whole tree.

Usage: validate.py <tpplc> <tpplc2> [--out results/validate.csv]
"""
import argparse, csv, json, os, subprocess, sys, tempfile

here = os.path.dirname(os.path.abspath(__file__))
models = os.path.abspath(os.path.join(here, "..", "..", "..", "lib", "models", "diversification"))
SEEDS = [1, 2, 3, 4, 5]

p = argparse.ArgumentParser()
p.add_argument("tpplc")
p.add_argument("tpplc2")
p.add_argument("--out", default=os.path.join(here, "results", "validate.csv"))
args = p.parse_args()
build = tempfile.mkdtemp(prefix="crbd-validate-")
full = json.load(open(os.path.join(models, "data", "testdata_crbd.json")))


def leaves(n):
    x = n["__data__"]
    return 1 if "left" not in x else leaves(x["left"]) + leaves(x["right"])


def subtree(n, k):
    x = n["__data__"]
    if "left" not in x:
        return None
    if leaves(n) == k:
        return n
    return subtree(x["left"], k) or subtree(x["right"], k)


DATA = {"full": full, "small": {"tree": subtree(full["tree"], 4), "rho": full["rho"]}}
for name, d in DATA.items():
    json.dump(d, open(os.path.join(build, name + ".json"), "w"))

w = csv.writer(open(args.out, "w", newline=""))
w.writerow(["data", "compiler", "config", "iterations", "seed", "mean0", "mean1"])


def run(cmd):
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        sys.exit(f"FAILED: {' '.join(cmd)}\n{res.stderr}")
    return res.stdout


def emit(*row):
    w.writerow(row)
    print(row, flush=True)


def tpplc(data, name, model, iterations):
    exe = os.path.join(build, "tpplc-" + name)
    if not os.path.exists(exe):
        run([args.tpplc, model, "--method", "mcmc", "--align", "--cps", "full", "--kernel", "--output", exe])
    for seed in SEEDS:
        out = run([exe, os.path.join(build, data + ".json"), "--seed", str(seed), "--iterations", str(iterations), "--sampling-period", "10"])
        s = json.loads(out)["samples"]
        s = s[len(s) // 10:]
        emit(data, "tpplc", name, iterations, seed, sum(x[0] for x in s) / len(s), sum(x[1] for x in s) / len(s))


def tpplc2(data, name, opts, iterations):
    d = os.path.join(build, "tpplc2-" + name)
    if not os.path.exists(d):
        run([sys.executable, os.path.join(here, "gen.py"), d] + opts)
        run([args.tpplc2, os.path.join(d, "main.tppl"), os.path.join(d, "crbd")])
    for seed in SEEDS:
        f = os.path.join(d, "data.json")
        json.dump({**DATA[data], "iterations": iterations, "burnIn": iterations // 10, "globalProb": 0.1, "seed": seed}, open(f, "w"))
        r = dict(l.split(" ") for l in run([os.path.join(d, "crbd"), f]).splitlines())
        emit(data, "tpplc2", name, iterations, seed, float(r["mean0"]), float(r["mean1"]))


TPPLC = {
    "analytical": os.path.join(models, "crbd_analytical.tppl"),
    "base": os.path.join(models, "crbd.tppl"),
    "aligned": os.path.join(here, "crbd-aligned-tpplc.tppl"),
}
TPPLC2 = {
    "base": [],
    "shortcut": ["shortcut=true"],
    "unaligned-create": ["unaligned=create"],
    "unaligned-none": ["unaligned=none"],
    "marker-bits": ["marker=bits"],
    "aligned": ["model=aligned"],
    "aligned-shortcut": ["model=aligned", "shortcut=true"],
    "aligned-refresh": ["model=aligned", "refresh=true"],
    "aligned-refresh-shortcut": ["model=aligned", "refresh=true", "shortcut=true"],
    "aligned-none-shortcut": ["model=aligned", "unaligned=none", "shortcut=true"],
}

for name, model in TPPLC.items():
    tpplc("small", name, model, 300000)
for name, opts in TPPLC2.items():
    tpplc2("small", name, opts, 300000)

tpplc("full", "analytical", TPPLC["analytical"], 1000000)
tpplc("full", "aligned", TPPLC["aligned"], 1000000)
tpplc2("full", "aligned", TPPLC2["aligned"], 1000000)
for name in ["aligned-shortcut", "aligned-refresh-shortcut", "aligned-none-shortcut"]:
    tpplc2("full", name, TPPLC2[name], 5000000)
