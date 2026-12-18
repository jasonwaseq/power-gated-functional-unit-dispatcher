################################################################################
# CADENCE GENUS -- Project_Top, BASELINE design
# ECE M216A Fall 2026 final project, Group 1
#
#   cd syn
#   genus -batch -f Genus_Synthesis_Baseline.tcl -log logs/baseline
#
# Nominal VDD, 600 ps clock, 20 ps uncertainty, no clock gating,
# conventional reset on every register, Lab 1 Kogge-Stone adder,
# Lab 2 ALU. Power uses ../sim/baseline/workload.vcd if present.
################################################################################
set VARIANT baseline
source genus_flow.tcl
