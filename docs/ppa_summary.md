# PPA summary — Group 1

Library ss0p72v125c (TSMC 16 nm ADFP), clock 600 ps, uncertainty 20 ps, I/O delays 0 ns, no exceptions.
Power: Genus/Joules, ModelSim RTL VCD of the 300-request workload (seed 216), 100% flop annotation, 600 ps operating period.
Delay = worst data path through each block (from timing_300paths / timing_block reports); Total = worst top-level path.

## Baseline (full library)

| Block | Area (µm²) | Delay (ps) | Internal P (µW) | Switching P (µW) | Leakage P (µW) |
|---|---|---|---|---|---|
| 64-bit Adder | 422.8 | 459 | 851.07 | 8.38 | 141.48 |
| 8-bit ALU | 146.2 | 478 | 167.88 | 10.15 | 46.39 |
| REG 16x16 | 434.2 | 261 | 1140.48 | 1.24 | 131.57 |
| FIFO | 662.2 | 418 | 1793.13 | 11.02 | 189.70 |
| Dispatcher | 311.8 | 418 | 950.77 | 26.79 | 91.99 |
| Power Controller | 39.6 | 418 | 83.27 | 3.88 | 12.63 |
| Other Logic | 0.9 | — | 0.19 | 2.31 | 0.51 |
| **Total** | **2017.7** | **459** | **4986.78** | **63.77** | **614.27** |

## Optimized (standard-Vt cells, clock gating)

| Block | Area (µm²) | Delay (ps) | Internal P (µW) | Switching P (µW) | Leakage P (µW) |
|---|---|---|---|---|---|
| 64-bit Adder | 182.0 | 555 | 27.19 | 11.34 | 5.01 |
| 8-bit ALU | 127.4 | 554 | 28.96 | 13.95 | 3.09 |
| REG 16x16 | 387.9 | 262 | 47.73 | 4.16 | 8.88 |
| FIFO | 470.1 | 514 | 85.19 | 16.91 | 11.94 |
| Dispatcher | 155.0 | 555 | 47.00 | 12.60 | 3.93 |
| Power Controller | 14.8 | 467 | 40.58 | 6.74 | 0.36 |
| Other Logic | 8.8 | 401 | 1.36 | 45.32 | 0.22 |
| **Total** | **1346.0** | **555** | **278.02** | **111.04** | **33.42** |

## Comparison

| Metric | Baseline | Optimized | Change |
|---|---|---|---|
| Total cell area | 2017.7 µm² | 1346.0 µm² | −33.3% |
| Total power | 5664.8 µW | 422.5 µW | −92.5% |
| Leakage | 614.3 µW | 33.4 µW | −94.6% |
| Worst slack | +91 ps | +0.2 ps | (both meet) |
| Workload cycles (300 completed) | 4401 | 3302 | −25.0% |
| Energy per completed request | 49.9 pJ | 2.79 pJ | −94.4% |
| FU latency ALU/ADD/REG | 2/2/1 | 1/1/1 | |

Energy per request = P_avg × cycles × 600 ps / 300.

## Modeled reduced VDD (optimized design, FUs only)

Lecture 14 alpha-power model (Von = 0.37 V, αd = 1.53), see low_vdd_model.md. Control blocks stay at 0.8 V.

| FU VDD | Equivalent target | Synthesis period | Timing | Area | Nominal-library power | Modeled power | E/request |
|---|---|---|---|---|---|---|---|
| 0.80 V | 580 ps | 600 ps | met (+0.2 ps) | 1346.0 µm² | 422.5 µW | 422.5 µW | 2.79 pJ |
| 0.70 V | 442 ps | 462 ps | met (0 ps) | 1356.2 µm² | 425.4 µW | 394.3 µW | 2.60 pJ |
| **0.68 V (selected)** | **414 ps** | **434 ps** | **met (0 ps)** | **1369.4 µm²** | **425.0 µW** | **387.7 µW (−93.2%)** | **2.56 pJ** |

Modeled power = nominal-library power − (1 − (V/0.8)²) × FU dynamic power; leakage not scaled.

## Attribution notes

- Optimized: response select is inside the dispatcher; payload packing mux and req_ready glue are Other Logic.
- Optimized Other Logic switching (45 µW) includes the top-level clock net to the 29 inferred clock gates and the input-port nets.
- Clock-gating cells are counted in the block that owns the gated registers.
- Ideal clock (no clock tree) in both designs, as in the labs.
