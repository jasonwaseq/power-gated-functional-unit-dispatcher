#!/bin/bash
################################################################################
# run_syn.sh -- run Genus for both designs (run sim/run_all.sh first for VCDs)
# ECE M216A Fall 2026 final project, Group 1
#   ./run_syn.sh                 baseline + optimized at 600 ps
#   ./run_syn.sh 462 434         also optimized at modeled low-VDD targets
# Bundles logs + reports into syn/results.tgz
################################################################################
cd "$(dirname "$0")"
command -v genus >/dev/null || { echo "ERROR: genus not on PATH (load the Cadence setup first)"; exit 1; }
mkdir -p logs
genus -batch -overwrite -f Genus_Synthesis_Baseline.tcl  -log logs/baseline_600
genus -batch -overwrite -f Genus_Synthesis_Optimized.tcl -log logs/optimized_600
for p in "$@"; do
    SYN_PERIOD_PS=$p genus -batch -overwrite -f Genus_Synthesis_Optimized.tcl -log logs/optimized_$p
done
echo; echo "Errors in logs:"; grep -H "^Error" logs/*.log || echo "  none"
echo; echo "Annotation (flops):"; grep -H -E "^  Flop " logs/*.log
tar czf results.tgz logs reports
echo; echo "Send syn/results.tgz"
