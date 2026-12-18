################################################################################
# constraints.tcl  -- timing boundary conditions, IDENTICAL for both designs
# ECE M216A Fall 2026 final project, Group 1
#
# Sourced by genus_flow.tcl after elaboration. Units: ns (library units).
#
#   SYN_PERIOD_PS : synthesis clock period. 600 for the nominal-VDD
#                   baseline. For a modeled reduced-VDD FU target use
#                   T_eq + 20, where T_eq = 580 / k(V) (k = delay increase
#                   at the reduced VDD from the lecture delay-vs-VDD curve).
#                   Example from the spec: k = 1.25 -> 464 + 20 = 484 ps.
#   CLK_UNC_PS    : 20 ps for every VDD (spec).
#
# I/O conditions: set to the course lab convention.
#   >>> Replace IN_DELAY_NS / OUT_DELAY_NS / DRIVE_CELL / OUT_LOAD with the
#   >>> values from the Lab 2 synthesis script if they differ.
################################################################################

if {![info exists SYN_PERIOD_PS]} { set SYN_PERIOD_PS 600 }
if {![info exists CLK_UNC_PS]}    { set CLK_UNC_PS    20  }
if {![info exists IN_DELAY_NS]}   { set IN_DELAY_NS   0.0 }
if {![info exists OUT_DELAY_NS]}  { set OUT_DELAY_NS  0.0 }
if {![info exists DRIVE_CELL]}    { set DRIVE_CELL    "" }
if {![info exists OUT_LOAD]}      { set OUT_LOAD      "" }

set CLK_PERIOD_NS [expr {$SYN_PERIOD_PS / 1000.0}]
set CLK_UNC_NS    [expr {$CLK_UNC_PS    / 1000.0}]

create_clock -name clk -period $CLK_PERIOD_NS [get_ports clk]
set_clock_uncertainty -setup $CLK_UNC_NS [get_clocks clk]

set DATA_INPUTS [get_ports {reset_n req_valid req_unit* req_opcode* req_a* req_b* \
                            req_addr* req_cin req_write}]

set_input_delay  $IN_DELAY_NS  -clock clk $DATA_INPUTS
set_output_delay $OUT_DELAY_NS -clock clk [all_outputs]

if {$DRIVE_CELL ne ""} { set_driving_cell -lib_cell $DRIVE_CELL $DATA_INPUTS }
if {$OUT_LOAD   ne ""} { set_load $OUT_LOAD [all_outputs] }

# No false paths and no multicycle paths: every path (including paths that
# cross block boundaries, input->output, and reset_n) is timed against clk.

puts "CONSTRAINTS: period=${SYN_PERIOD_PS}ps uncertainty=${CLK_UNC_PS}ps \
in_delay=${IN_DELAY_NS}ns out_delay=${OUT_DELAY_NS}ns \
drive='${DRIVE_CELL}' load='${OUT_LOAD}'"
