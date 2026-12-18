################################################################################
# run_sim.do -- ModelSim batch run for one design + one testbench
# ECE M216A Fall 2026 final project, Group 1
#
# From the sim/ directory:
#   vsim -c -l logs/baseline_tb_Project_Top.log -do "do run_sim.do baseline tb_Project_Top"
#   designs   : baseline | optimized
#   testbench : tb_Project_Top | tb_fu_units | tb_workload
# Each design compiles into sim/<design>/work; tb_workload writes
# sim/<design>/workload.vcd (read by the Genus scripts).
################################################################################
quietly set DESIGN $1
quietly set TB     $2
file mkdir $DESIGN
cd $DESIGN
if {[file exists work]} { vdel -lib work -all }
vlib work
eval vlog -work work [lsort [glob ../../rtl/$DESIGN/*.v]] ../../tb/$TB.v
vsim -c -voptargs=+acc work.$TB
run -all
quit -f
