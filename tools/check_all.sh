#!/bin/sh
# check_all.sh - the week 2 "done" check. Run from the repo root:
#     sh tools/check_all.sh
# Milestone 3 = every unit testbench prints PASS.
# Milestone 4 (simulation half) = the C programs print the right answer on the
# full system (core + 64 KB DMEM + UART + 7-seg). The board half is manual.
mkdir -p sim_out
pass() { echo "  $1"; }
# skip a check whose files are not committed yet: have FILE... || continue
have() { for f in "$@"; do [ -e "$f" ] || { echo "  SKIP: $f not in the repo yet"; return 1; }; done; }

echo "== Milestone 3: unit testbenches"
python3 tests/decode_ref.py >/dev/null
[ -e tests/gen_m5_vectors.py ] && python3 tests/gen_m5_vectors.py >/dev/null
have tb/tb_dot4.v rtl/dot4_unit.v && { iverilog -o sim_out/tb_dot4 tb/tb_dot4.v rtl/dot4_unit.v && pass "$(vvp -n sim_out/tb_dot4 | grep -E 'PASS|FAIL')"; }
have tb/tb_decoder.v rtl/neurorv_decode.v && { iverilog -I rtl -o sim_out/tb_dec tb/tb_decoder.v rtl/neurorv_decode.v && pass "$(vvp -n sim_out/tb_dec | grep -E 'PASS|FAIL')"; }
have tb/tb_perf_counters.v rtl/perf_counters.v && { iverilog -I rtl -o sim_out/tb_pc tb/tb_perf_counters.v rtl/perf_counters.v && pass "$(vvp -n sim_out/tb_pc | grep -E 'PASS|FAIL')"; }
have tb/tb_requant_relu.v rtl/requant_relu.v && { iverilog -o sim_out/tb_rq tb/tb_requant_relu.v rtl/requant_relu.v && pass "$(vvp -n sim_out/tb_rq | grep -E 'PASS|FAIL')"; }
have tb/tb_argmax.v rtl/argmax_unit.v && { iverilog -o sim_out/tb_am tb/tb_argmax.v rtl/argmax_unit.v && pass "$(vvp -n sim_out/tb_am | grep -E 'PASS|FAIL')"; }
have tb/tb_hw_loop.v rtl/hw_loop_unit.v && { iverilog -g2012 -o sim_out/tb_hw tb/tb_hw_loop.v rtl/hw_loop_unit.v && pass "$(vvp -n sim_out/tb_hw | grep -E '^(PASS|FAIL)')"; }
have tb/tb_uart_peripheral.v rtl/uart_peripheral.v rtl/uart_tx.v rtl/uart_rx.v && { iverilog -o sim_out/tb_up tb/tb_uart_peripheral.v rtl/uart_peripheral.v rtl/uart_tx.v rtl/uart_rx.v && pass "$(vvp -n sim_out/tb_up | grep -E 'PASS|FAIL')"; }
have milestone1/tb_top_uart.v milestone1/top_uart.v rtl/uart_tx.v rtl/uart_rx.v && {
  iverilog -o sim_out/tb_uart milestone1/tb_top_uart.v milestone1/top_uart.v rtl/uart_tx.v rtl/uart_rx.v 2>/dev/null &&
  pass "uart: $(vvp -n sim_out/tb_uart | grep -iE 'pass|fail' | tail -1)"; }

echo "== Milestone 4 (simulation): C programs on the full system"
pass "$(sh tools/run_soc.sh hello AB AB | grep -E 'PASS|FAIL')"
pass "$(sh tools/run_soc.sh rv32i_test 'RV32I OK' | grep -E 'PASS|FAIL')"
pass "$(sh tools/run_soc.sh memtest 'KB)' | grep -E 'PASS|FAIL')"
pass "$(sh tools/run_soc.sh matvec "$(python3 tools/matvec_ref.py)" | grep -E 'PASS|FAIL')"
pass "$(sh tools/run_soc.sh fir "$(python3 tools/fir_ref.py)" | grep -E 'PASS|FAIL')"
