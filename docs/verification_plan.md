# Verification plan — Group 1

## ALU opcode table (Lab 2 encoding, used unchanged in both designs)

| inst | Operation | Definition | Result range / encoding |
|---|---|---|---|
| 000 | Unsigned addition | A+B | 0 to 510, zero-extended |
| 001 | Subtraction | A−B | −255 to 255, 16-bit two's complement |
| 010 | Unsigned multiplication | A×B | 0 to 65,025, all 16 bits |
| 011 | Bitwise AND | A&B | 0 to 255, zero-extended |
| 100 | Bitwise XOR | A^B | 0 to 255, zero-extended |
| 101 | Unused | 0 | always 0 |
| 110 | Subtract, multiply by 4 | 4×(A−B) | −1020 to 1020, 16-bit two's complement |
| 111 | Unused | 0 | always 0 |

## Testbenches

* **tb_Project_Top.v**: self-checking system testbench, the same file for both designs.
  Scoreboard with an independent reference model, protocol checkers, coverage bins
  (an empty bin counts as an error), deadlock watchdog (120 cycles), and a global timeout.
* **tb_fu_units.v**: the FUs alone. Exhaustive ALU (8 × 256 × 256), adder carry
  corner cases plus 20,000 random vectors, register file. Operands are scrambled right
  after the start edge, which proves each FU captures its inputs at the start edge.
* **tb_workload.v**: deterministic 300-request power workload (seed 216). It is
  self-checked and writes the VCD.

## Spec checklist → where it is checked

| Requirement | Stimulus | Checker |
|---|---|---|
| All ALU ops, unused codes, boundary values | T2 (8 ops × 36 boundary pairs + spec table), T8, tb_fu_units exhaustive | scoreboard vs model; model itself checked against the spec boundary table (T0) |
| Adder carry propagation / cin / cout | T3 (64-bit ripple, max+max+1, carry out of every bit), T8 | scoreboard; bins for cin, cout, full propagation |
| REG read, write, overwrite, retention in SLEEP | T4, T6, T7, T8 | scoreboard with regfile model; overwrite and retained-read bins |
| Back-to-back, simultaneous enq/deq | T2–T6 (no gaps) | b2b and push&pop bins; occupancy model |
| FIFO empty / partial / full | T1, T5, T8 | `full`/`empty` vs occupancy model; occupancy histogram |
| FIFO ordering, pointer wraparound | all | in-order scoreboard (out-of-order detection); wrap bin |
| Backpressure | T2–T8 | `req_ready == !full \| pop`; fields held until accepted |
| Wake-up exactly 10 cycles | every request | WAKING run = 10 then ACTIVE; start only after a fresh full wake-up; start edge ≥ n+10 |
| Same / different FU consecutive | T6, T8 | same-FU / different-FU bins; FU back in SLEEP after done |
| Reset during wake-up and execution, with pending requests | T7(a–d), random resets in T8 | outputs 0 in reset, no stale responses, regfile cleared, FIFO empty after reset |
| Randomized sequences | T8 (3000 requests, seed 216, random gaps, random resets) | everything above |
| Incorrect / missing / duplicated / out-of-order responses | — | scoreboard, end-of-test accepted = responses + canceled, watchdog |
| No FIFO bypass, one request in service | — | no pop on empty; second pop before response = error; response latency ≥ 12 |

## Mutation test (testbench quality)

Each bug was injected into a copy of the RTL and the system testbench was rerun.

| Mutant | First error reported |
|---|---|
| wake-up 9 cycles | start before a complete 10-cycle wake-up |
| wake-up 11 cycles | WAKING longer than 10 cycles |
| start one cycle early | execution began before edge n+10 |
| no enqueue when full + pop | req_ready != !full \| pop |
| empty-FIFO bypass | pop of an empty FIFO |
| ALU 4×(A−B) → 2×(A−B) | WRONG response data |
| adder ignores cin | WRONG response data |
| Kogge-Stone carry from wrong level | WRONG response data |
| done held 2 cycles | unexpected response (duplicate) |
| FIFO read pointer stuck | WRONG response data (order) |
| regfile not reset | WRONG response data |
| regfile corrupts on read | WRONG response data |
| regfile write data bit flip | WRONG response data |
| same-FU re-wake without SLEEP | FU not returned to SLEEP |
| sleep never requested | FU not returned to SLEEP / >1 FU awake |
| req_ready high during reset | req_ready not 0 during reset |
| FIFO count not reset | fifo_full mismatch / X on req_ready |

All 17 mutants are detected; the unmodified designs report 0 errors.
