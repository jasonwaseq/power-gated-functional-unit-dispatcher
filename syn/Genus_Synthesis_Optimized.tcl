################################################################################
# CADENCE GENUS -- Project_Top, OPTIMIZED design
# ECE M216A Fall 2026 final project, Group 1
#
#   cd syn
#   genus -batch -f Genus_Synthesis_Optimized.tcl -log logs/optimized
#
#   Modeled reduced-VDD point (equivalent 0.8 V timing target):
#   SYN_PERIOD_PS=462 genus -batch -f Genus_Synthesis_Optimized.tcl -log logs/opt_462
#
# Same library, corner, I/O conditions and clock as the baseline.
# Differences: optimized RTL, integrated clock gating, power-aware and
# incremental optimization, VCD-driven activity. Power is always
# reported at the 600 ps operating period.
################################################################################
set VARIANT optimized
source genus_flow.tcl
