# `crbd`: `tpplc` (lightweight MCMC, aligned, CPS) against `tpplc2`

Run with `make bench-tpplc2` in the root of the repository (about an
hour, one process at a time). `validate.py` (about half an hour) is
run separately.

## Files

- `mcmc.tppl`: the events (`assumeAligned`, `assumeUnaligned`,
  `observe`, `logWeight`) and the MCMC runner, as a function over a
  `GraphStep`.
- `markers.tppl`: two markers for the runner: a range of aligned
  assumes plus a count of unaligned ones, and an integer with bits.
- `crbd-model.tppl`: port of `lib/models/diversification/crbd.tppl`
  (2 aligned assumes).
- `crbd-aligned-model.tppl`, `crbd-aligned-tpplc.tppl`: the variant
  where the first waiting time of each branch is aligned (108 aligned
  assumes), for `tpplc2` and `tpplc`.
- `gen.py`: generates one configuration (model, kind of unaligned
  draws, marker, shortcut, refresh, counting) as a directory to
  compile with `tpplc2`.
- `bench.py`, `summary.py`: the benchmark; raw data in
  `results/raw.csv`, tables in `results/summary.md`.
- `validate.py`: posterior checks; `results/validate.csv`.

## Method

- `tpplc`: `--method mcmc --align --cps full --kernel`, timed with
  `--sampling-period` equal to the number of iterations, so that no
  samples are stored or printed. Statistics come from separate runs.
- 100 000 iterations, seeds 1 to 5, 10% burn-in. Inference time per
  iteration excludes initialization: for `tpplc2` the runner measures
  it, for `tpplc` a run of one iteration with the same seed is
  subtracted (that run also includes process start and reading data,
  thus the two "initialization" columns are not comparable).
- Both compilers give OCaml the same options.

## Results (see `results/summary.md` for all numbers)

Inference, µs per iteration (median of five seeds):

| Model | Global prob. | `tpplc` | `tpplc2` | Ratio |
|---|---|---|---|---|
| base | 0 | 16.1 | 58.4 | 3.6× |
| base | 0.1 | 37.8 | 201.0 | 5.3× |
| base | 0.5 | 113.0 | 684.0 | 6.1× |
| base | 1 | 202.9 | 1236.9 | 6.1× |
| aligned | 0 | 24.5 | 3.0 | 0.12× |
| aligned | 0.1 | 55.9 | 138.8 | 2.5× |
| aligned | 0.5 | 132.8 | 619.9 | 4.7× |
| aligned | 1 | 231.2 | 1236.2 | 5.3× |

One change at a time from base model, global probability 0.1
(`tpplc`: 37.8):

| Configuration | µs per iteration | Note |
|---|---|---|
| base | 201.0 | |
| marker as bits | 145.1 | same chain |
| data at compile-time | 224.3 | same chain; compiling takes 27 s instead of 2 s |
| shortcut reject | 68.9 | |
| unaligned draws only created | 49.5 | different kernel: 0.7% accepted |
| unaligned draws not events | 30.0 | different kernel: 0.7% accepted |

Aligned model, global probability 0.1 (`tpplc`: 55.9):

| Configuration | µs per iteration |
|---|---|
| aligned | 138.8 |
| + shortcut | 4.2 |
| + shortcut, data at compile-time | 5.9 |
| + shortcut, refresh step | 4.3 |
| + shortcut, unaligned draws not events | 1.7 |
| + shortcut, unaligned draws not events, data at compile-time | 2.3 |

## Findings

1. **The port of the base model is the same chain as `tpplc`**: the
   posterior means are equal seed by seed at every global probability.
2. **All kernels are correct on a small tree.** On a subtree with four
   leaves every configuration of both compilers agrees with the
   analytical model within sampling error (`validate.csv`, "small").
3. **On the whole tree the timings are not a comparison of inference
   quality.**
   - Base model: neither compiler is anywhere near the posterior after
     100 000 iterations (lambda 0.023 against 0.158 analytically).
     Global steps are practically never accepted, and local steps do
     not draw the hidden values anew.
   - Aligned model: `tpplc` reaches the posterior in 1 000 000
     iterations (0.154 ± 0.004). `tpplc2` does not in 5 000 000
     (0.08 to 0.09, mu far too low). The cause is not known. The two
     differ in what a local step does with unaligned values: `tpplc`
     re-uses them by position until the run diverges and draws the
     rest anew, `tpplc2` keeps every value that still exists. A step
     that draws all unaligned values anew (`refresh`) did not help.
   - The agreed gate (within three standard errors of `tpplc`) thus
     fails for most aligned configurations; their timings are costs
     per iteration only.
4. **Where the time goes in `tpplc2`.** The cost follows the number of
   events handled, at 0.3 to 0.55 µs per event when most are events
   that can be updated, and about 0.1 µs when unaligned draws are
   only created or not events. A global step handles about 2300
   events (1.2 ms); `tpplc` does the same work in 0.2 ms.
5. **Local steps are where the graph pays off**, but only when few
   events depend on the change: 8 events per local step in the
   aligned model (3.0 µs against 24.5), 195 in the base model, where
   every local step changes `lambda` or `epsilon`, which everything
   depends on (58.4 µs against 16.1).
6. **Shortcut reject** removes most of the cost of global steps, since
   nearly all of them reach a zero weight early.
7. **Data at compile-time does not help**: about 12% slower, and the
   compilation goes from 2 s to 27 s.
8. **The marker matters once it carries data**: with the count of
   unaligned assumes in it, the range marker (a record) is 39% slower
   than the integer one. Before the count was added (an earlier run,
   update type `()`), the two were equally fast (149 µs).

## Deviations from the plan

- The range marker also counts unaligned assumes, and its update is
  the change of that count, not `()`. The `refresh` step needs it.
- `refresh` is an addition, off by default.
- The integer marker counts unaligned assumes in its low 20 bits; one
  shared bit cannot be updated when an unaligned assume is deleted.
  It supports 42 aligned assumes.

## Flambda and `-unbox-closures`

The whole benchmark was rerun twice with an flambda build of OCaml 5.4.0
(opam switch `flambda`, `boot` rebuilt with it), without changing either
compiler: once as is (both already pass `-O3`, which only has an effect
with flambda), in `results-flambda/`, and once with
`OCAMLPARAM="_,unbox-closures=1"`, in `results-flambda-unbox/`.

- Flambda with `-O3` makes inference 15-30% faster for both compilers
  (ratio to non-flambda 0.70-0.86 in every configuration).
- Adding `-unbox-closures` removes that gain for both compilers: it is
  1.2-1.6 times slower than flambda alone, i.e., about the same as without
  flambda. `-unbox-closures-factor` 1 gives the same, 100 is in between.
- The ratio between `tpplc2` and `tpplc` is unchanged by either setting
  (within 10%).
- Compile time is 2-4 times longer with `-unbox-closures` for run-time
  data, and 6-15 times longer (4-7 minutes) with `--data`.
- Posterior means are identical across the three settings, run by run.

## Profiling: where the time goes

Measured with `perf`, the GC statistics of the OCaml runtime
(`OCAMLRUNPARAM=v=0x400`), and allocation sampling (`Gc.Memprof` prepended
to the generated OCaml), on flambda `-O3` builds of the base model, seed
1, 20,000 iterations. Single runs, so treat differences under 10% as noise.

- With the default minor heap (256k words), 85% of a global-step run and
  55-65% of a local-step run of `tpplc2` output is GC (`tpplc`: 40% and
  11%). A global step allocates 318k words (`tpplc`: 156k), more than the
  minor heap, so each proposal is caught by a minor collection half-built
  and promoted: 41% of all allocated words are promoted (`tpplc`: 7%), and
  are then marked and swept though most die on rejection.
- Allocation by kind (global steps): closures stored in the graph for
  later updates 21% (80% promoted), continuations between blocks 21%
  (die young), other graph-side closures and records about 30%, the
  `Range` marker 18%, event step values 6%.
- `-unbox-closures` increases allocation by 28% (global) and 22% (local),
  which is why it is slower.

Inference time, µs per iteration (default minor heap / large minor heap,
`s=32M` for global and `s=8M` for local steps):

| | global prob. 1 | global prob. 0 |
|---|---|---|
| `tpplc` | 163 / 137 | 11.7 / 12.0 |
| `tpplc2` | 946 / 242 | 44.3 / 22.6 |
| `tpplc2`, bits marker | 675 / 178 | 29 / 18 |
| `tpplc2`, `inline = true` | 508 / 165 | 11.6 / 8.2 |
| `tpplc2`, `inline = true`, bits marker | 403 / 136 | 9.1 / 7.4 |

`inline = true` gives a different chain (other means and acceptance rate
for the same seed); on the 4-leaf tree three seeds give lambda 0.147-0.203
and mu 0.068-0.088 against 0.175 and 0.099 analytically, which is not
enough to call it validated.

## Compile-time data: not viable for now

Left aside after these observations (base model, flambda `-O3`):

- Without `inline = true`, `--data` makes the program about 12% slower to
  run and compilation takes 25-45 s instead of 2-3 s.
- With `inline = true`, `tpplc2 --data` did not produce a program: one
  build exited with code 2 after 569 s (error message not captured), and a
  second was stopped after 6 minutes with `tpplc2` at 1.2 GB.

## Correction: `inline = true` was broken when the numbers above were taken

Every figure for `inline = true` earlier in this file was measured
with a compiler bug: the block analysis in `compile.mc` numbered the
values of the top layer from 0 instead of from the number of inputs
of the graph. With the root inlined into the top layer, calls from
there were told that arguments cannot change, so parts of the graph
were never updated. That did less work and gave wrong weights.

How it was found: a deterministic model with the shape of `crbd`,
where the weight is a function of the two returned values, with the
runner comparing its incrementally kept weight to a from-scratch
computation at every iteration. Not inlined: equal to 1e-11. Inlined:
off by hundreds. After the fix both are equal to 1e-11 and the two
chains are bit-identical.

With the fix (flambda `-O3`, seed 1, 20,000 iterations; 400,000 for
the aligned model):

| | not inlined | inlined |
|---|---|---|
| base, global steps: time | 16.9 s | 12.6 s |
| base, global steps: allocated | 5.81 G words | 4.67 G |
| base, local steps: time | 0.75 s | 0.55 s |
| base, local steps: allocated | 794 M | 691 M |
| aligned, local steps: time | 0.81 s | 0.75 s |
| aligned, local steps: allocated | 894 M | 1064 M |

Small tree, 300,000 iterations, five seeds, global probability 0.1
(analytical: 0.1752 and 0.0993):

| | lambda | mu | acceptance |
|---|---|---|---|
| base | 0.1677 | 0.0924 | 0.765 |
| base, inlined | 0.1675 | 0.0842 | 0.762 |
| aligned | 0.1667 | 0.0923 | 0.562 |
| aligned, inlined | 0.1695 | 0.0936 | 0.561 |
