#!/usr/bin/env python3
"""Benchmark of `crbd`: `tpplc` (lightweight MCMC, aligned, CPS) against `tpplc2`.

Usage: bench.py <tpplc> <tpplc2> [--iterations N] [--seeds N] [--out DIR]

Everything is run strictly one process at a time. Raw measurements are
written to <out>/raw.csv, one row per run; `summary.py` turns them into
tables.
"""
import argparse
import csv
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

here = os.path.dirname(os.path.abspath(__file__))
treeppl = os.path.abspath(os.path.join(here, "..", "..", ".."))
models = os.path.join(treeppl, "lib", "models", "diversification")
data_file = os.path.join(models, "data", "testdata_crbd.json")

GLOBAL_PROBS = [0.0, 0.1, 0.5, 1.0]

# name -> (options for gen.py, data at compile-time?, global probabilities)
TPPLC2_CONFIGS = {
    # The base configuration, and the sweep of the global probability
    "base": ({}, False, GLOBAL_PROBS),
    "aligned": ({"model": "aligned"}, False, GLOBAL_PROBS),
    # One change at a time from the base
    "unaligned-create": ({"unaligned": "create"}, False, [0.1]),
    "unaligned-none": ({"unaligned": "none"}, False, [0.1]),
    "marker-bits": ({"marker": "bits"}, False, [0.1]),
    "static-data": ({}, True, [0.1]),
    "shortcut": ({"shortcut": "true"}, False, [0.1]),
    "aligned-refresh": ({"model": "aligned", "refresh": "true"}, False, [0.1]),
    "aligned-refresh-shortcut": ({"model": "aligned", "refresh": "true", "shortcut": "true"}, False, [0.1]),
    # Hand-picked combinations
    "pick-same-kernel": ({"model": "aligned", "shortcut": "true"}, True, [0.1]),
    "pick-fastest": ({"model": "aligned", "unaligned": "none", "shortcut": "true"}, True, [0.1]),
    # The above two without compile-time data, to see what it contributes
    "aligned-shortcut": ({"model": "aligned", "shortcut": "true"}, False, [0.1]),
    "aligned-none-shortcut": ({"model": "aligned", "unaligned": "none", "shortcut": "true"}, False, [0.1]),
}

TPPLC_MODELS = {
    "base": os.path.join(models, "crbd.tppl"),
    "aligned": os.path.join(here, "crbd-aligned-tpplc.tppl"),
}

FIELDS = [
    "compiler", "config", "phase", "global_prob", "seed", "iterations",
    "wall_s", "init_ms", "infer_ms", "mean0", "mean1", "accept_rate", "extra",
]


def run(cmd, **kwargs):
    """Runs one process to completion, returning (wall seconds, stdout, stderr)."""
    start = time.perf_counter()
    res = subprocess.run(cmd, capture_output=True, text=True, **kwargs)
    wall = time.perf_counter() - start
    if res.returncode != 0:
        sys.exit(f"FAILED ({res.returncode}): {' '.join(cmd)}\n{res.stdout}\n{res.stderr}")
    return wall, res.stdout, res.stderr


def parse_kv(out):
    res = {}
    for line in out.splitlines():
        key, _, value = line.partition(" ")
        res[key] = float(value)
    return res


def main():
    p = argparse.ArgumentParser()
    p.add_argument("tpplc")
    p.add_argument("tpplc2")
    p.add_argument("--iterations", type=int, default=100000)
    p.add_argument("--seeds", type=int, default=5)
    p.add_argument("--out", default=os.path.join(here, "results"))
    p.add_argument("--only", default=None, help="comma-separated configurations to run")
    args = p.parse_args()
    tpplc, tpplc2 = os.path.abspath(args.tpplc), os.path.abspath(args.tpplc2)
    iterations = args.iterations
    burn_in = iterations // 10
    seeds = list(range(1, args.seeds + 1))
    only = set(args.only.split(",")) if args.only else None
    os.makedirs(args.out, exist_ok=True)
    build = tempfile.mkdtemp(prefix="crbd-bench-")

    with open(data_file) as f:
        data = json.load(f)

    out_file = open(os.path.join(args.out, "raw.csv"), "w", newline="")
    writer = csv.DictWriter(out_file, fieldnames=FIELDS)
    writer.writeheader()

    def emit(**row):
        writer.writerow(row)
        out_file.flush()
        print("  ", {k: v for k, v in row.items() if k != "extra"}, flush=True)

    def data_json(directory, gp, seed):
        path = os.path.join(directory, f"data-{gp}-{seed}.json")
        with open(path, "w") as f:
            json.dump({**data, "iterations": iterations, "burnIn": burn_in, "globalProb": gp, "seed": seed}, f)
        return path

    # === tpplc ===
    for name, model in TPPLC_MODELS.items():
        if only and f"tpplc-{name}" not in only:
            continue
        print(f"=== tpplc {name}", flush=True)
        exe = os.path.join(build, f"tpplc-{name}")
        wall, _, _ = run([tpplc, model, "--method", "mcmc", "--align", "--cps", "full", "--kernel", "--output", exe])
        emit(compiler="tpplc", config=name, phase="compile", wall_s=wall)
        for gp in GLOBAL_PROBS:
            for seed in seeds:
                common = [exe, data_file, "--seed", str(seed), "--mcmc-global-prob", str(gp), "--infer-time"]
                # Initialization: everything up to and including the first
                # sample, measured as a run of a single iteration.
                init_wall, _, _ = run(common + ["--iterations", "1"])
                # Timing: keep (almost) no samples, which removes the cost
                # of storing and printing them
                wall, _, err = run(common + ["--iterations", str(iterations), "--sampling-period", str(iterations)])
                infer_ms = json.loads(err)["Inference time (ms)"]
                emit(compiler="tpplc", config=name, phase="time", global_prob=gp, seed=seed,
                     iterations=iterations, wall_s=wall, init_ms=init_wall * 1000, infer_ms=infer_ms)
                # Statistics: a separate run that keeps every sample
                _, out, _ = run(common + ["--iterations", str(iterations)])
                samples = json.loads(out)["samples"][burn_in + 1:]
                moves = sum(1 for a, b in zip(samples, samples[1:]) if a != b)
                emit(compiler="tpplc", config=name, phase="stats", global_prob=gp, seed=seed,
                     iterations=iterations,
                     mean0=sum(s[0] for s in samples) / len(samples),
                     mean1=sum(s[1] for s in samples) / len(samples),
                     accept_rate=moves / (len(samples) - 1))

    # The analytical model, as an outside reference for the posterior
    if not only or "tpplc-analytical" in only:
        print("=== tpplc analytical", flush=True)
        exe = os.path.join(build, "tpplc-analytical")
        run([tpplc, os.path.join(models, "crbd_analytical.tppl"), "--method", "mcmc", "--align", "--cps", "full", "--kernel", "--output", exe])
        for seed in seeds:
            _, out, _ = run([exe, data_file, "--seed", str(seed), "--iterations", str(iterations)])
            samples = json.loads(out)["samples"][burn_in + 1:]
            emit(compiler="tpplc", config="analytical", phase="stats", global_prob=0.1, seed=seed,
                 iterations=iterations,
                 mean0=sum(s[0] for s in samples) / len(samples),
                 mean1=sum(s[1] for s in samples) / len(samples))

    # === tpplc2 ===
    for name, (opts, static, gps) in TPPLC2_CONFIGS.items():
        if only and name not in only:
            continue
        print(f"=== tpplc2 {name}", flush=True)
        gen_opts = [f"{k}={v}" for k, v in opts.items()]
        directory = os.path.join(build, f"tpplc2-{name}")
        run([sys.executable, os.path.join(here, "gen.py"), directory] + gen_opts)
        main_file = os.path.join(directory, "main.tppl")
        exe = os.path.join(directory, "crbd")
        if not static:
            wall, _, _ = run([tpplc2, main_file, exe])
            emit(compiler="tpplc2", config=name, phase="compile", wall_s=wall)
        for gp in gps:
            for seed in seeds:
                d = data_json(directory, gp, seed)
                if static:
                    # The run parameters are part of the data, thus each
                    # run needs its own executable
                    wall, _, _ = run([tpplc2, main_file, exe, "--data", d])
                    emit(compiler="tpplc2", config=name, phase="compile", global_prob=gp, seed=seed, wall_s=wall)
                    cmd = [exe]
                else:
                    cmd = [exe, d]
                wall, out, _ = run(cmd)
                r = parse_kv(out)
                emit(compiler="tpplc2", config=name, phase="time", global_prob=gp, seed=seed,
                     iterations=iterations, wall_s=wall, init_ms=r["initMs"], infer_ms=r["inferMs"],
                     mean0=r["mean0"], mean1=r["mean1"], accept_rate=r["acceptRate"],
                     extra=json.dumps({"aligned": r["aligned"], "initTries": r["initTries"]}))

        # Event counts, from a separate build
        directory = os.path.join(build, f"tpplc2-{name}-count")
        run([sys.executable, os.path.join(here, "gen.py"), directory, "count=true"] + gen_opts)
        exe = os.path.join(directory, "crbd")
        run([tpplc2, os.path.join(directory, "main.tppl"), exe])
        for gp in gps:
            _, out, _ = run([exe, data_json(directory, gp, 1)])
            r = parse_kv(out)
            counts = {k: v for k, v in r.items() if k.startswith(("create", "update", "delete", "aborts"))}
            emit(compiler="tpplc2", config=name, phase="count", global_prob=gp, seed=1,
                 iterations=iterations, extra=json.dumps(counts))

    out_file.close()
    shutil.rmtree(build)
    print("Done:", os.path.join(args.out, "raw.csv"))


main()
