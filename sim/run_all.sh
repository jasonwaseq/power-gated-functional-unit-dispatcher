#!/bin/bash
################################################################################
# run_all.sh -- run every testbench on both designs with ModelSim
# ECE M216A Fall 2026 final project, Group 1
# Logs: sim/logs/<design>_<tb>.log   VCDs: sim/<design>/workload.vcd
################################################################################
cd "$(dirname "$0")"
command -v vsim >/dev/null || { echo "ERROR: vsim not on PATH (load the ModelSim setup first)"; exit 1; }
mkdir -p logs
fail=0
for d in baseline optimized; do
    for tb in tb_fu_units tb_Project_Top tb_workload; do
        log=logs/${d}_${tb}.log
        echo ">>> $d / $tb"
        rm -f $log
        vsim -c -l $log -do "do run_sim.do $d $tb" > /dev/null
        if [ -f $log ] && grep -q "PASSED" $log && ! grep -q "FAILED" $log; then
            grep -E "ERRORS =|elapsed cycles|completed requests|PASSED" $log
        else
            echo "  FAILED or no log"; fail=1
        fi
    done
done
echo
[ $fail -eq 0 ] && echo "Summary: all 6 runs PASSED" || echo "Summary: SOME RUNS FAILED"
