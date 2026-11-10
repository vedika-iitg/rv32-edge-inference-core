#!/bin/sh

set -e
P=${1:?usage: run_soc.sh PROGRAM [EXPECT] [RX]}
make -C sw "$P" >/dev/null
mkdir -p sim_out && cp "sw/build/$P/imem.hex" "sw/build/$P/dmem.hex" sim_out/
[ -n "$4" ] && cp "$4" sim_out/rxfile.hex
# week 3: every module in rtl/ and rtl/core/ except the board top (it uses the
# MMCM, which Icarus does not have). Same file list as the Vivado project.
iverilog -g2012 -I rtl/core -I rtl -o sim_out/tb_soc tb/tb_soc.v \
    $(ls rtl/*.v | grep -v top_fpga.v) rtl/core/*.v
cd sim_out && vvp -n tb_soc +EXPECT="${2:-hello}" +RX="${3:-}" ${4:+ +RXHEX=rxfile.hex} ${CYCLES:+ +CYCLES=$CYCLES} | grep -v VCD
