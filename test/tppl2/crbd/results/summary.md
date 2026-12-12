## Posterior

| Compiler | Configuration | Global prob. | lambda (mean ± s.e.) | mu (mean ± s.e.) | Moved | Compared with tpplc (same model and global prob.) |
|---|---|---|---|---|---|---|
| tpplc | aligned | 0.0 | 0.07559 ± 0.02644 | 0.00582 ± 0.00287 | 1.0% |  |
| tpplc | aligned | 0.1 | 0.12880 ± 0.00719 | 0.01588 ± 0.00458 | 0.9% |  |
| tpplc | aligned | 0.5 | 0.11730 ± 0.00435 | 0.00980 ± 0.00292 | 0.5% |  |
| tpplc | aligned | 1.0 | 0.02937 ± 0.00135 | 0.01683 ± 0.00269 | 0.0% |  |
| tpplc | analytical | 0.1 | 0.15780 ± 0.00024 | 0.04037 ± 0.00043 |  |  |
| tpplc | base | 0.0 | 0.00404 ± 0.00188 | 0.00172 ± 0.00078 | 83.8% |  |
| tpplc | base | 0.1 | 0.02343 ± 0.00256 | 0.00225 ± 0.00057 | 64.0% |  |
| tpplc | base | 0.5 | 0.03302 ± 0.00248 | 0.00628 ± 0.00130 | 37.6% |  |
| tpplc | base | 1.0 | 0.02937 ± 0.00135 | 0.01683 ± 0.00269 | 0.0% |  |
| tpplc2 | aligned | 0.0 | 0.02477 ± 0.01232 | 0.00066 ± 0.00036 | 90.0% | within 3 s.e. (1.7, 1.8) |
| tpplc2 | aligned | 0.1 | 0.08999 ± 0.00838 | 0.00491 ± 0.00162 | 63.7% | OUTSIDE 3 s.e. (3.5, 2.3) |
| tpplc2 | aligned | 0.5 | 0.06520 ± 0.01148 | 0.00379 ± 0.00126 | 38.4% | OUTSIDE 3 s.e. (4.2, 1.9) |
| tpplc2 | aligned | 1.0 | 0.02453 ± 0.00176 | 0.01145 ± 0.00200 | 0.0% | within 3 s.e. (2.2, 1.6) |
| tpplc2 | aligned-none-shortcut | 0.1 | 0.01738 ± 0.00162 | 0.00606 ± 0.00135 | 81.7% | OUTSIDE 3 s.e. (15.1, 2.1) |
| tpplc2 | aligned-refresh | 0.1 | 0.09289 ± 0.01161 | 0.00394 ± 0.00041 | 62.6% | within 3 s.e. (2.6, 2.6) |
| tpplc2 | aligned-refresh-shortcut | 0.1 | 0.08095 ± 0.01284 | 0.00196 ± 0.00044 | 65.0% | OUTSIDE 3 s.e. (3.3, 3.0) |
| tpplc2 | aligned-shortcut | 0.1 | 0.07498 ± 0.00686 | 0.00306 ± 0.00142 | 66.6% | OUTSIDE 3 s.e. (5.4, 2.7) |
| tpplc2 | base | 0.0 | 0.00404 ± 0.00188 | 0.00172 ± 0.00078 | 83.8% | within 3 s.e. (0.0, 0.0) |
| tpplc2 | base | 0.1 | 0.02343 ± 0.00256 | 0.00225 ± 0.00057 | 64.3% | within 3 s.e. (0.0, 0.0) |
| tpplc2 | base | 0.5 | 0.03302 ± 0.00248 | 0.00628 ± 0.00130 | 37.7% | within 3 s.e. (0.0, 0.0) |
| tpplc2 | base | 1.0 | 0.02937 ± 0.00135 | 0.01683 ± 0.00269 | 0.0% | within 3 s.e. (0.0, 0.0) |
| tpplc2 | marker-bits | 0.1 | 0.02343 ± 0.00256 | 0.00225 ± 0.00057 | 64.3% | within 3 s.e. (0.0, 0.0) |
| tpplc2 | pick-fastest | 0.1 | 0.01738 ± 0.00162 | 0.00606 ± 0.00135 | 81.7% | OUTSIDE 3 s.e. (15.1, 2.1) |
| tpplc2 | pick-same-kernel | 0.1 | 0.07498 ± 0.00686 | 0.00306 ± 0.00142 | 66.6% | OUTSIDE 3 s.e. (5.4, 2.7) |
| tpplc2 | shortcut | 0.1 | 0.02289 ± 0.00235 | 0.00556 ± 0.00148 | 69.3% | within 3 s.e. (0.2, 2.1) |
| tpplc2 | static-data | 0.1 | 0.02343 ± 0.00256 | 0.00225 ± 0.00057 | 64.3% | within 3 s.e. (0.0, 0.0) |
| tpplc2 | unaligned-create | 0.1 | 0.02506 ± 0.00064 | 0.00498 ± 0.00237 | 0.7% | within 3 s.e. (0.6, 1.1) |
| tpplc2 | unaligned-none | 0.1 | 0.02506 ± 0.00064 | 0.00498 ± 0.00237 | 0.7% | within 3 s.e. (0.6, 1.1) |

## Time

| Compiler | Configuration | Global prob. | Wall time, s: median (range) | Initialization, ms: median | Inference, µs/iteration: median | Relative to tpplc |
|---|---|---|---|---|---|---|
| tpplc | aligned | 0.0 | 2.49 (1.56–3.28) | 40.3 | 24.5 | 1.00× (aligned) |
| tpplc | aligned | 0.1 | 5.63 (5.00–5.75) | 43.5 | 55.9 | 1.00× (aligned) |
| tpplc | aligned | 0.5 | 13.32 (13.20–13.69) | 44.1 | 132.8 | 1.00× (aligned) |
| tpplc | aligned | 1.0 | 23.16 (22.85–23.29) | 44.4 | 231.2 | 1.00× (aligned) |
| tpplc | base | 0.0 | 1.64 (1.64–2.07) | 51.3 | 16.1 | 1.00× (base) |
| tpplc | base | 0.1 | 3.83 (3.76–4.07) | 41.7 | 37.8 | 1.00× (base) |
| tpplc | base | 0.5 | 11.35 (11.28–11.58) | 58.7 | 113.0 | 1.00× (base) |
| tpplc | base | 1.0 | 20.36 (20.05–20.53) | 42.5 | 202.9 | 1.00× (base) |
| tpplc2 | aligned | 0.0 | 0.38 (0.28–0.46) | 4.7 | 3.0 | 0.12× (aligned) |
| tpplc2 | aligned | 0.1 | 13.96 (12.90–14.25) | 4.5 | 138.8 | 2.48× (aligned) |
| tpplc2 | aligned | 0.5 | 62.02 (59.62–62.45) | 9.2 | 619.9 | 4.67× (aligned) |
| tpplc2 | aligned | 1.0 | 123.67 (122.49–124.19) | 5.3 | 1236.2 | 5.35× (aligned) |
| tpplc2 | aligned-none-shortcut | 0.1 | 0.17 (0.17–0.18) | 0.3 | 1.7 | 0.03× (aligned) |
| tpplc2 | aligned-refresh | 0.1 | 14.02 (12.99–14.23) | 5.8 | 139.3 | 2.49× (aligned) |
| tpplc2 | aligned-refresh-shortcut | 0.1 | 0.44 (0.42–0.45) | 0.3 | 4.3 | 0.08× (aligned) |
| tpplc2 | aligned-shortcut | 0.1 | 0.42 (0.38–0.49) | 0.3 | 4.2 | 0.07× (aligned) |
| tpplc2 | base | 0.0 | 5.88 (5.48–7.32) | 103.5 | 58.4 | 3.62× (base) |
| tpplc2 | base | 0.1 | 20.21 (19.55–21.00) | 84.3 | 201.0 | 5.31× (base) |
| tpplc2 | base | 0.5 | 68.51 (67.93–70.12) | 86.8 | 684.0 | 6.05× (base) |
| tpplc2 | base | 1.0 | 123.74 (120.40–131.78) | 84.6 | 1236.9 | 6.10× (base) |
| tpplc2 | marker-bits | 0.1 | 14.59 (14.11–15.18) | 61.6 | 145.1 | 3.84× (base) |
| tpplc2 | pick-fastest | 0.1 | 0.24 (0.23–0.26) | 1.0 | 2.3 | 0.04× (aligned) |
| tpplc2 | pick-same-kernel | 0.1 | 0.59 (0.50–0.91) | 1.0 | 5.9 | 0.10× (aligned) |
| tpplc2 | shortcut | 0.1 | 6.90 (5.85–7.74) | 0.7 | 68.9 | 1.82× (base) |
| tpplc2 | static-data | 0.1 | 22.53 (21.70–23.93) | 91.6 | 224.3 | 5.93× (base) |
| tpplc2 | unaligned-create | 0.1 | 4.97 (4.92–5.09) | 11.7 | 49.5 | 1.31× (base) |
| tpplc2 | unaligned-none | 0.1 | 3.02 (2.92–3.07) | 5.7 | 30.0 | 0.79× (base) |

## Events per iteration (tpplc2, seed 1)

| Configuration | Global prob. | createAligned | updateAligned | createUnaligned | updateUnaligned | createObserve | updateObserve | deleteObserve | createWeight | updateWeight | deleteWeight | aborts | Total | µs per event |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| aligned | 0.0 | 0.01 | 2.95 | 0.16 | 0.19 | 1.00 | 2.47 | 1.01 | 0.04 | 0.00 | 0.03 | 0.00 | 7.8 | 0.38 |
| aligned | 0.1 | 0.01 | 13.35 | 181.93 | 1.57 | 11.71 | 13.29 | 15.31 | 8.11 | 0.20 | 3.92 | 0.00 | 249.4 | 0.56 |
| aligned | 0.5 | 0.01 | 55.75 | 881.79 | 0.98 | 55.78 | 54.68 | 64.27 | 39.27 | 1.01 | 10.52 | 0.00 | 1164.1 | 0.53 |
| aligned | 1.0 | 0.01 | 108.00 | 1777.35 | 1.00 | 110.44 | 106.00 | 114.17 | 78.31 | 2.00 | 8.17 | 0.00 | 2305.5 | 0.54 |
| aligned-none-shortcut | 0.1 | 0.00 | 2.60 | 0.00 | 0.00 | 1.61 | 1.52 | 1.79 | 0.32 | 0.10 | 0.18 | 0.16 | 8.1 | 0.21 |
| aligned-refresh | 0.1 | 0.01 | 13.40 | 175.22 | 1.73 | 11.98 | 13.27 | 15.75 | 8.45 | 0.21 | 4.05 | 0.00 | 244.1 | 0.57 |
| aligned-refresh-shortcut | 0.1 | 0.00 | 3.93 | 2.61 | 1.29 | 1.53 | 3.78 | 2.09 | 0.51 | 0.10 | 0.49 | 0.29 | 16.3 | 0.26 |
| aligned-shortcut | 0.1 | 0.00 | 3.88 | 2.51 | 1.30 | 1.50 | 3.73 | 2.05 | 0.49 | 0.10 | 0.48 | 0.28 | 16.1 | 0.26 |
| base | 0.0 | 0.00 | 1.00 | 0.38 | 61.12 | 0.04 | 132.06 | 0.00 | 0.02 | 0.00 | 0.00 | 0.00 | 194.6 | 0.30 |
| base | 0.1 | 0.00 | 1.10 | 183.29 | 75.47 | 11.12 | 133.02 | 11.02 | 7.91 | 0.20 | 0.40 | 0.00 | 423.5 | 0.47 |
| base | 0.5 | 0.00 | 1.50 | 891.69 | 110.53 | 55.18 | 121.10 | 55.22 | 39.28 | 1.00 | 2.18 | 0.00 | 1277.7 | 0.54 |
| base | 1.0 | 0.00 | 2.00 | 1773.14 | 107.00 | 110.26 | 106.00 | 116.94 | 78.02 | 2.00 | 10.94 | 0.00 | 2306.3 | 0.54 |
| marker-bits | 0.1 | 0.00 | 1.10 | 183.29 | 75.47 | 11.12 | 127.62 | 11.02 | 7.91 | 0.10 | 0.40 | 0.00 | 418.0 | 0.35 |
| pick-fastest | 0.1 | 0.00 | 2.60 | 0.00 | 0.00 | 1.61 | 1.52 | 1.79 | 0.32 | 0.10 | 0.18 | 0.16 | 8.1 | 0.29 |
| pick-same-kernel | 0.1 | 0.00 | 3.88 | 2.51 | 1.30 | 1.50 | 3.73 | 2.05 | 0.49 | 0.10 | 0.48 | 0.28 | 16.1 | 0.37 |
| shortcut | 0.1 | 0.00 | 1.10 | 6.47 | 81.11 | 0.66 | 122.39 | 0.62 | 0.25 | 0.10 | 0.01 | 0.10 | 212.7 | 0.32 |
| static-data | 0.1 | 0.00 | 1.10 | 183.29 | 75.47 | 11.12 | 133.02 | 11.02 | 7.91 | 0.20 | 0.40 | 0.00 | 423.5 | 0.53 |
| unaligned-create | 0.1 | 0.00 | 1.10 | 281.83 | 0.00 | 60.89 | 78.88 | 67.58 | 16.38 | 1.10 | 6.55 | 0.00 | 514.3 | 0.10 |
| unaligned-none | 0.1 | 0.00 | 1.10 | 0.00 | 0.00 | 60.89 | 78.88 | 67.58 | 16.38 | 1.10 | 6.55 | 0.00 | 232.5 | 0.13 |

## Compile time, s (median)

| Compiler | Configuration | Seconds |
|---|---|---|
| tpplc | aligned | 2.3 |
| tpplc | base | 2.6 |
| tpplc2 | aligned | 1.7 |
| tpplc2 | aligned-none-shortcut | 1.4 |
| tpplc2 | aligned-refresh | 1.8 |
| tpplc2 | aligned-refresh-shortcut | 1.5 |
| tpplc2 | aligned-shortcut | 1.6 |
| tpplc2 | base | 1.9 |
| tpplc2 | marker-bits | 1.9 |
| tpplc2 | pick-fastest | 23.1 |
| tpplc2 | pick-same-kernel | 27.4 |
| tpplc2 | shortcut | 1.6 |
| tpplc2 | static-data | 26.6 |
| tpplc2 | unaligned-create | 1.4 |
| tpplc2 | unaligned-none | 1.5 |
