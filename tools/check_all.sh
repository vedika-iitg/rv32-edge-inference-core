#!/bin/sh
# check_all.sh - the "done" check (weeks 2 to 4). Run from the repo root:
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
have tb/tb_board_io.v rtl/board_io.v && { iverilog -o sim_out/tb_io tb/tb_board_io.v rtl/board_io.v && pass "$(vvp -n sim_out/tb_io | grep -E 'PASS|FAIL')"; }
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

# ---------------------------------------------------------------------------
# Week 3 (M5, M6): the NeuroRV instructions INSIDE the core, tested from C.
# Each check is skipped until the commit that wires its unit is on main.
wired() { grep -q "$2" "$1" 2>/dev/null || { echo "  SKIP: $3 not wired into the core yet"; return 1; }; }
echo "== Week 3: custom instructions in the core (C tests on the full system)"
have sw/tests/counters_test.c && wired rtl/core/pipeline.v perf_counters "counters (H2)" &&
  pass "$(sh tools/run_soc.sh counters_test 'COUNTERS OK' | grep -E '^(PASS|FAIL)(:|$)')"
have sw/tests/dot4_test.c && wired rtl/core/execute.v dot4_unit "DOT4 (V1)" &&
  pass "$(sh tools/run_soc.sh dot4_test 'DOT4 OK' | grep -E '^(PASS|FAIL)(:|$)')"
have sw/tests/hwloop_test.c && wired rtl/core/pipeline.v hw_loop_unit "hardware loop (Y1)" &&
  pass "$(sh tools/run_soc.sh hwloop_test 'HWLOOP OK' | grep -E '^(PASS|FAIL)(:|$)')"
have sw/tests/nn_ops_test.c && wired rtl/core/execute.v requant_relu "rqrelu/relu/argmax (B9)" &&
  pass "$(sh tools/run_soc.sh nn_ops_test 'NN_OPS OK' | grep -E '^(PASS|FAIL)(:|$)')"
have sw/tests/insn_check.c && wired rtl/core/execute.v requant_relu "rqrelu/relu/argmax (B9)" &&
  pass "$(sh tools/run_soc.sh insn_check 'SELFTEST OK' | grep -E '^(PASS|FAIL)(:|$)')"
echo "== Week 3: workloads, plain vs custom instructions (same answer, fewer cycles)"
have sw/tests/matvec_dot4.c && wired rtl/core/pipeline.v hw_loop_unit "hardware loop (Y1)" &&
  pass "$(sh tools/run_soc.sh matvec_dot4 "$(python3 tools/matvec_ref.py)" | grep -E '^(PASS|FAIL)(:|$)')"
have sw/tests/fir_fast.c && wired rtl/core/pipeline.v hw_loop_unit "hardware loop (Y1)" &&
  pass "$(sh tools/run_soc.sh fir_fast "$(python3 tools/fir_ref.py)" | grep -E '^(PASS|FAIL)(:|$)')"
have sw/tests/image_echo.c tests/vectors/mnist_test0.hex &&
  pass "$(sh tools/run_soc.sh image_echo 'nonzero_words=45/196' i tests/vectors/mnist_test0.hex | grep -E '^(PASS|FAIL)(:|$)')"
have sw/tests/mnist.c sw/include/mnist_model.h sw/include/mnist_images.h && wired rtl/core/execute.v dot4_unit "DOT4 (V1)" &&
  pass "$(sh tools/run_soc.sh mnist 'MNIST OK' d | grep -E '^(PASS|FAIL)(:|$)')"
echo "(not run here: the plain MNIST path, 3.9M cycles, about 3 minutes:"
echo "  CYCLES=6000000 sh tools/run_soc.sh mnist RESULT i tests/vectors/mnist_test0.hex)"

# Mini demo (27 Oct): sw/tests/mnist_demo.c. 'f' = zero-skip engine only, on
# MNIST test image 0; the expected line is the 10 scores of the Python model.
echo "== Mini demo: mnist_demo, zero-skip engine, scores equal to Python"
have sw/tests/mnist_demo.c sw/tests/mnist_demo_asm.S rtl/board_io.v && wired rtl/core/execute.v requant_relu "rqrelu/relu/argmax (B9)" &&
  pass "$(sh tools/run_soc.sh mnist_demo 'SCO -1498 -3292 1472 3841 -3940 -877 -5938 8434 1090 2102' f tests/vectors/mnist_test0.hex | grep -E '^(PASS|FAIL)(:|$)')"
echo "(not run here: all four engines, about 5 minutes:"
echo "  CYCLES=6000000 sh tools/run_soc.sh mnist_demo RESULT i tests/vectors/mnist_test0.hex)"

# Week 4: the 3x3 convolution layer (sw/include/conv.h). conv = plain RV32I;
# conv_fast = plain, DOT4, DOT4 + hardware loop + rqrelu, and it prints the
# CHECK only if all three agree. The expected CHECK comes from the Python model.
echo "== Week 4: 3x3 convolution, plain vs custom instructions (same answer, fewer cycles)"
have sw/tests/conv.c sw/include/conv.h tools/conv_ref.py &&
  pass "$(sh tools/run_soc.sh conv "$(python3 tools/conv_ref.py 0)" 0 | grep -E '^(PASS|FAIL)(:|$)')"
have sw/tests/conv_fast.c sw/include/conv.h tools/conv_ref.py &&
  pass "$(sh tools/run_soc.sh conv_fast "$(python3 tools/conv_ref.py 3)" 3 | grep -E '^(PASS|FAIL)(:|$)')"
