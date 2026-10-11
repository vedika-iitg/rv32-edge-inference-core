#!/bin/sh
# Regenerate both timing diagrams from RTL simulation.
#   sh run_timing.sh branch    -> timing_waveform.png        (bne loop, Vedika)
#   sh run_timing.sh hwloop    -> timing_waveform_hwloop.png (lp.setup loop, Yukta)
# Needs iverilog, python3, matplotlib, Pillow. Each run uses its own folder
# because memory.v always loads ./imem.hex and ./dmem.hex.
set -e
cd "$(dirname "$0")"
case "$1" in
  branch) IMEM=imem.hex;        DRAW=draw_waveform.py;        CSV=trace.csv ;;
  hwloop) IMEM=imem_hwloop.hex; DRAW=draw_waveform_hwloop.py; CSV=trace_hwloop.csv ;;
  *) echo "usage: sh run_timing.sh branch|hwloop"; exit 1 ;;
esac
mkdir -p "run_$1" && cd "run_$1"
cp "../$IMEM" imem.hex && cp ../dmem.hex dmem.hex
iverilog -g2005 -I ../../rtl -o sim ../../rtl/tb_trace.v ../../rtl/pipeline.v ../../rtl/memory.v ../../rtl/dot4_unit.v
vvp -n sim > sim.log
grep RESULT sim.log                                  # expect a3=31707 a4=17 exception=0
grep -E '^(cyc|[0-9])' sim.log > "$CSV"
python3 "../$DRAW" "$CSV"
echo "figure written to $(pwd)"
