################################################################################
# genus_flow.tcl -- common Genus flow for both designs
# ECE M216A Fall 2026 final project, Group 1
#
# Do not run directly; run Genus_Synthesis_Baseline.tcl or
# Genus_Synthesis_Optimized.tcl (they set VARIANT and source this file).
# Run from the Linux shell in syn/, not from inside a Genus prompt:
#   genus -batch -f Genus_Synthesis_Baseline.tcl -log logs/baseline
#
# Environment overrides (optional):
#   SYN_PERIOD_PS  synthesis period in ps (default 600; see constraints.tcl)
#   VCD_FILE       workload VCD (default ../sim/<variant>/workload.vcd)
#   VCD_SCOPE      default tb_workload/dut
#   POWER_PERIOD_PS operating period for power (default 600, never change)
#   VT_MODE        all | svt  (default: baseline all, optimized svt)
################################################################################

#------------------------------------------------------------------------------
# 0. Settings
#------------------------------------------------------------------------------
if {![info exists VARIANT]} { set VARIANT baseline }

proc envdef {name def} {
    if {[info exists ::env($name)]} { return $::env($name) }
    return $def
}

set SYN_PERIOD_PS   [envdef SYN_PERIOD_PS 600]
set POWER_PERIOD_PS [envdef POWER_PERIOD_PS 600]
set VCD_FILE        [envdef VCD_FILE  ../sim/${VARIANT}/workload.vcd]
set VCD_SCOPE       [envdef VCD_SCOPE tb_workload/dut]

set VT_MODE         [envdef VT_MODE [expr {$VARIANT eq "optimized" ? "svt" : "all"}]]

set TAG  ${VARIANT}_${SYN_PERIOD_PS}ps_${VT_MODE}
set RPT  reports/${TAG}
set OUT  outputs/${TAG}
file mkdir $RPT
file mkdir $OUT

#------------------------------------------------------------------------------
# 1. Technology library (course lab convention: TSMC 16 nm ADFP, NLDM)
#------------------------------------------------------------------------------
set LIB_PATH /w/apps4/Synopsys/TSMC/CAD_TSMC-16-ADFP-FFC_Muse/Executable_Package/Collaterals/IP/stdcell/N16ADFP_StdCell/NLDM

set LIB_SLOW $LIB_PATH/N16ADFP_StdCellss0p72v125c.lib
set LIB_FAST $LIB_PATH/N16ADFP_StdCellff0p88vm40c.lib

set_db init_lib_search_path $LIB_PATH
# Setup (max-delay) analysis at the worst-case corner ss0p72v125c, as in the
# Lab 1 script. Same library and corner for baseline and optimized.
set_db library $LIB_SLOW
# The library has no asynchronous-preset flip-flop. The Lab 2 ALU resets its
# instruction register to 3'b111, so let Genus implement preset flops as
# reset flops with inverted D/Q (same logic and reset behavior). Applied to
# both designs so the boundary conditions stay identical.
set_db lbr_seq_in_out_phase_opto true

#------------------------------------------------------------------------------
# 2. RTL
#------------------------------------------------------------------------------
# Clock gating must be enabled before elaboration
if {$VARIANT eq "optimized"} {
    set_db lp_insert_clock_gating true
} else {
    set_db lp_insert_clock_gating false
}

# Threshold-voltage cell selection (env VT_MODE: all | svt).
# Baseline uses the full library; the optimized design defaults to
# standard-Vt cells only (no *LVT cells) to cut leakage.
if {$VT_MODE eq "svt"} {
    set lvt [get_db lib_cells *LVT]
    if {[llength $lvt] > 0} { set_db $lvt .dont_use true }
    puts "VT_MODE=svt: [llength $lvt] LVT lib cells marked dont_use"
} else {
    puts "VT_MODE=all: full library"
}

set RTL_DIR ../rtl/${VARIANT}
if {$VARIANT eq "baseline"} {
    set RTL_FILES {kogge_stone_64.v Lab2_ALU.v fu_adder.v fu_alu.v fu_regfile.v
                   req_fifo.v power_ctrl.v dispatcher.v Project_Top.v}
} else {
    set RTL_FILES {fu_adder.v fu_alu.v fu_regfile.v
                   req_fifo.v power_ctrl.v dispatcher.v Project_Top.v}
}
set_db init_hdl_search_path $RTL_DIR
read_hdl -language v2001 $RTL_FILES
elaborate Project_Top
current_design Project_Top
check_design -unresolved > $RPT/check_design_elab.rpt

#------------------------------------------------------------------------------
# 3. Constraints (identical boundary conditions for both designs)
#------------------------------------------------------------------------------
source constraints.tcl

#------------------------------------------------------------------------------
# 4. Synthesis settings
#------------------------------------------------------------------------------
# Keep the block hierarchy so area/power/timing can be reported per block.
set_db auto_ungroup none

set_db syn_generic_effort high
set_db syn_map_effort     high
set_db syn_opt_effort     high

if {$VARIANT eq "optimized"} {
    # Integrated clock gating on every enable-register group (FIFO entry
    # fields, hold register, regfile rows, FU result registers, counter).
    # (clock gating already enabled before elaboration)
    # Power-aware optimization (leakage + dynamic)
    catch { set_db design_power_effort high }
    catch { set_db lp_power_analysis_effort high }
    # Activity-driven optimization from the workload VCD (if present)
    if {[file exists $VCD_FILE]} {
        if {[catch {read_vcd -static -vcd_scope $VCD_SCOPE $VCD_FILE}]} {
            catch {read_vcd -vcd_scope $VCD_SCOPE $VCD_FILE}
        }
    }
}

#------------------------------------------------------------------------------
# 5. Synthesis
#------------------------------------------------------------------------------
syn_generic
syn_map
syn_opt
if {$VARIANT eq "optimized"} {
    # incremental pass: gate sizing / area recovery on non-critical paths
    syn_opt -incremental
}

#------------------------------------------------------------------------------
# 6. Timing reports at the synthesis period
#------------------------------------------------------------------------------
report_timing -max_paths 20 -nworst 1        > $RPT/timing.rpt
report_timing -max_paths 300 -nworst 1       > $RPT/timing_300paths.rpt
catch { check_timing_intent -verbose          > $RPT/check_timing_intent.rpt }
report_qor                                    > $RPT/qor.rpt

# Worst path through each block (paths entering or leaving the block)
set BLOCKS {u_add u_alu u_rf u_fifo u_disp u_pwr}
foreach b $BLOCKS {
    set f $RPT/timing_block_${b}.rpt
    set ok 0
    if {![catch {set hp [get_db hinst:Project_Top/$b .hpins]}] && [llength $hp] > 0} {
        if {![catch {report_timing -max_paths 1 -through $hp > $f}]} { set ok 1 }
    }
    if {!$ok} { catch {report_timing -max_paths 1 -through [get_pins $b/*] > $f} }
}

#------------------------------------------------------------------------------
# 7. Area / gates / clock gating
#------------------------------------------------------------------------------
report_area                                   > $RPT/area.rpt
catch { report_area -depth 1                  > $RPT/area_blocks.rpt }
report_gates                                  > $RPT/gates.rpt
catch { report_clock_gating                   > $RPT/clock_gating.rpt }
check_design -unresolved                      > $RPT/check_design.rpt

#------------------------------------------------------------------------------
# 8. Power at the 600 ps operating period with workload activity
#------------------------------------------------------------------------------
if {$SYN_PERIOD_PS != $POWER_PERIOD_PS} {
    # Timing was closed against the equivalent (tighter) target; power is
    # always normalized to the real 600 ps operating period.
    create_clock -name clk -period [expr {$POWER_PERIOD_PS / 1000.0}] [get_ports clk]
    set_clock_uncertainty -setup [expr {$CLK_UNC_PS / 1000.0}] [get_clocks clk]
    report_timing -max_paths 5 -nworst 1      > $RPT/timing_at_600ps.rpt
}

set vcd_ok 0
if {[file exists $VCD_FILE]} {
    if {![catch {read_vcd -static -vcd_scope $VCD_SCOPE $VCD_FILE} msg]} {
        set vcd_ok 1
    } elseif {![catch {read_vcd -vcd_scope $VCD_SCOPE $VCD_FILE} msg]} {
        set vcd_ok 1
    }
    puts "VCD annotation of $VCD_FILE : ok=$vcd_ok $msg"
} else {
    puts "WARNING: $VCD_FILE not found -- power uses default switching activity"
}

report_power                                  > $RPT/power.rpt
if {[catch {report_power -by_hierarchy -levels 2 > $RPT/power_blocks.rpt}]} {
    catch {report_power -by_hierarchy > $RPT/power_blocks.rpt}
}
foreach b $BLOCKS {
    catch { report_power [get_db hinst:Project_Top/$b] > $RPT/power_block_${b}.rpt }
}
# VCD annotation coverage is printed in the log by read_vcd ("Annotation Report")

#------------------------------------------------------------------------------
# 9. Outputs
#------------------------------------------------------------------------------
write_hdl > $OUT/Project_Top_${VARIANT}.vg
write_sdc > $OUT/Project_Top_${VARIANT}.sdc
write_sdf > $OUT/Project_Top_${VARIANT}.sdf

puts "============================================================"
puts " GENUS DONE : $VARIANT"
puts "   synthesis period  : $SYN_PERIOD_PS ps (uncertainty $CLK_UNC_PS ps)"
puts "   power period      : $POWER_PERIOD_PS ps, VCD annotated = $vcd_ok, VT_MODE = $VT_MODE"
puts "   reports           : $RPT"
puts "============================================================"
