# ECE M216A Fall 2026 Final Project — Group 1

RTL design, verification and optimization of `Project_Top`: a 3-entry
request FIFO, a dispatcher, a per-FU power controller (10-cycle wake-up)
and three functional units (64-bit adder, 8-bit ALU, 16×16 register file).

```
rtl/baseline/    baseline RTL (Lab 1 Kogge-Stone adder, Lab 2 ALU unchanged)
rtl/optimized/   optimized RTL (same top-level interface and protocol)
tb/              tb_Project_Top.v  self-checking system testbench (both designs)
                 tb_fu_units.v     FU unit test (exhaustive ALU, adder, regfile)
                 tb_workload.v     300-request power workload, writes workload.vcd
sim/             run_sim.do, run_all.sh (ModelSim); logs/ written by run_all.sh
syn/             Genus_Synthesis_Baseline.tcl, Genus_Synthesis_Optimized.tcl,
                 genus_flow.tcl (common flow), constraints.tcl (common SDC)
docs/            verification_plan.md (opcode table, checks, coverage map)
                 low_vdd_model.md (Lecture 14 alpha-power model, equivalent targets)
                 ppa_summary.md (baseline vs optimized PPA tables)
syn/reports/     Genus reports per run; syn/logs/ Genus logs
```

## How to run

From the Linux shell (not from inside a Genus prompt):
```bash
cd sim && ./run_all.sh          # 6 ModelSim runs; logs in sim/logs, VCDs in sim/<design>/
cd ../syn && ./run_syn.sh       # Genus: baseline + optimized at 600 ps
./run_syn.sh 462 434            # optional: optimized at modeled 0.70 V / 0.68 V targets
```
Reports go to `syn/reports/<variant>_<period>ps/`. Run the simulations
first: the Genus scripts read `sim/<design>/workload.vcd` for power.

## ALU instruction encoding (Lab 2, unchanged — no new opcodes)

| opcode | operation | result (16 b) |
|---|---|---|
| 000 | A + B | unsigned, 0..510, zero-extended |
| 001 | A − B | signed two's complement, −255..255 |
| 010 | A × B | unsigned, 0..65025 |
| 011 | A & B | unsigned, zero-extended |
| 100 | A ^ B | unsigned, zero-extended |
| 101 | unused | 0 |
| 110 | 4 × (A − B) | signed two's complement, −1020..1020 |
| 111 | unused | 0 |

## Architecture summary

| | Baseline | Optimized |
|---|---|---|
| FIFO entry | 139 b, all fields, reset | 131 b compressed; 23 b narrow field + 108 b adder-only field written only for ADD; no data reset |
| Dispatcher | FSM IDLE→WAKE→EXEC→RESP, 139 b hold reg, 68 b response regs | `busy` flag, 131 b split hold reg (wide part loaded only for ADD), no response regs (done-gated AND-OR select) |
| Power ctrl | 3 independent FSMs, 3 × 4-bit counters | 3 × (waking, active) flops, one shared counter |
| Adder | Lab 1 Kogge-Stone, 129 b input regs + 65 b output reg | behavioral `a+b+cin` (Genus picks the architecture), 65 b output reg only |
| ALU | Lab 2 ALU (19 b input regs, 16 b output reg) | no input regs, shared 9-bit add/sub, 16 b output reg |
| REG | 16×16 with reset, 16 b read reg | same storage; per-row write enable; read reg loads on reads only |
| Start edge | n+11 (samples registered `fu_active`) | n+10 (last WAKING cycle drives start) |
| FU latency (start→done) | ALU 2, ADD 2, REG 1 | ALU 1, ADD 1, REG 1 |
| Service (pop→pop) | 15 cycles (REG 14) | 11 cycles (12 if the next request uses the same FU) |
| Flops (from RTL) | 1156, all with async reset | 897, 273 with reset |
| Clock gating | off | Genus ICG on all enable groups |

## Verification status

ModelSim DE 2024.2: all six runs PASS (logs in `sim/logs/`).
Baseline workload: 300 requests in 4401 cycles. Optimized: 300 requests in 3302 cycles.
Genus: area 2017.7 → 1346.0 µm² (−33.3%), power 5664.8 → 422.5 µW (−92.5%), both meet 600 ps. Testbench quality was checked by mutation testing: 17
injected bugs, all detected (see docs/verification_plan.md).
