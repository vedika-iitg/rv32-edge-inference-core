#!/bin/sh
# run_soc.sh PROGRAM [EXPECT] [RX] - build sw/tests/PROGRAM.c and run it on the
# whole system in Icarus Verilog (tb/tb_soc.v). Run from the repo root.
#   sh tools/run_soc.sh hello hello AB
set -e
P=${1:?usage: run_soc.sh PROGRAM [EXPECT] [RX]}
make -C sw "$P" >/dev/null
mkdir -p sim_out && cp "sw/build/$P/imem.hex" "sw/build/$P/dmem.hex" sim_out/
iverilog -g2012 -I rtl/core -o sim_out/tb_soc tb/tb_soc.v rtl/soc.v rtl/memory.v \
    rtl/mmio_decoder.v rtl/uart_peripheral.v rtl/uart_tx.v rtl/uart_rx.v \
    rtl/seven_seg_peripheral.v rtl/core/pipeline.v rtl/core/IF_ID.v \
    rtl/core/execute.v rtl/core/wb.v
cd sim_out && vvp -n tb_soc +EXPECT="${2:-hello}" +RX="${3:-}" ${CYCLES:+ +CYCLES=$CYCLES} | grep -v VCD
