# Reduced-VDD model (optimized design, functional units)

**Curve used:** the alpha-power delay model from Lecture 14 (Energy-Delay
Optimization, slide 14.8, D. Markovic):

    Delay ∝ VDD / (VDD − Von)^αd,   Von = 0.37 V,  αd = 1.53

The lecture fit was made against FO4 simulations with VDDref = 1.2 V. Here it
is renormalized to the 0.8 V nominal supply:

    k(V) = [V / (V − 0.37)^1.53] / [0.8 / (0.43)^1.53]
    T_eq = 580 ps / k(V),   synthesis period = T_eq + 20 ps (tCU = 20 ps at every VDD)
    Dynamic power scales as (V / 0.8)^2; leakage is reported unscaled (nominal library)

| VDD (V) | k | T_eq (ps) | Synthesis period (ps) | Dynamic scale |
|---|---|---|---|---|
| 0.80 | 1.000 | 580.0 | 600 | 1.000 |
| 0.75 | 1.133 | 512.1 | 532 | 0.879 |
| 0.72 | 1.233 | 470.3 | 490 | 0.810 |
| 0.70 | 1.312 | 442.1 | 462 | 0.766 |
| 0.68 | 1.402 | 413.6 | 434 | 0.722 |
| 0.65 | 1.566 | 370.3 | 390 | 0.660 |
| 0.62 | 1.777 | 326.4 | 346 | 0.601 |
| 0.60 | 1.954 | 296.9 | 317 | 0.562 |

**Assumptions**
- The model is an approximation for design-space exploration. All reported
  delay, area and leakage numbers come from the nominal library
  (ss0p72v125c). Reduced-VDD power is a modeled estimate.
- Only the functional units are assumed to run at the reduced VDD. The FIFO,
  dispatcher and power controller stay at 0.8 V, and their power is not scaled.
- The whole design is synthesized at the equivalent period. That is exact for
  the FU paths and conservative for the control paths. Level shifters are
  not modeled.
- Power is always analyzed at the real 600 ps operating period with the
  workload VCD.
