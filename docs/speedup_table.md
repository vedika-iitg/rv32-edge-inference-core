# Per-feature speedup table (milestone 9)

Our abstract promises "five complete C programs executed on the board with baseline-vs-custom cycle comparisons: MNIST classifier, matrix-vector product, 3×3 convolution, FIR filter, and instruction self test", and a per-feature speedup table. This is that table.

**How the numbers are measured.** Each program times its own versions with the cycle counter (`rdcycle`, CSR 0xC00), so the numbers are clock cycles, not time. The counter counts the same cycles in simulation and on the FPGA, so the same program and the same input give exactly the same number on both. At our 50 MHz clock, 50,000 cycles = 1 ms. The numbers below are from the RTL simulation of `main` (`tb/tb_soc.v`). The board column says where the same build has been run on the Nexys A7.

**The columns** (each one adds a feature to the one before):
- **plain**: RV32I only. Every multiply is a call to libgcc's `__mulsi3`, because RV32I has no multiply instruction.
- **DOT4**: our `dot4` instruction (4 int8 multiply-adds in one cycle), in ordinary C loops.
- **+ loop**: + the hardware loop (`lp.setup`), and where the program has them, `rqrelu` and `argmax`. Written in assembly.
- **+ zero-skip**: MNIST only. The program first lists the 4-pixel words that are not all zero and computes only those. This is software that uses the hardware above, not a new hardware unit.

## The five programs

| Program (file) | What it computes | plain | DOT4 | + loop | + zero-skip | Best speedup | Answer checked against |
|---|---|---|---|---|---|---|---|
| MNIST classifier (`mnist_demo`, test image 0) | 784-32-10 int8 network | 3,870,049 | 52,312 (74×) | 26,341 (147×) | 12,136 (319×) | **319×** (about 280× on average over test images 0–99) | Python model: all 32 hidden values and 10 scores |
| Matrix × vector (`matvec_dot4`) | 16×64 int8 matrix times a vector | 193,726 | 2,170 (89×) | 1,468 (132×) | | **132×** | `tools/matvec_ref.py` |
| 3×3 convolution (`conv_fast`, test image 0) | 28×28 image → 26×26, one 3×3 filter, requantise + ReLU | 203,373 | 11,109 (18×) | 8,879 (23×) | | **23×** (21–27× over the 10 built-in images) | `tools/conv_ref.py` |
| FIR filter (`fir_fast`) | 8 taps × 64 outputs | 86,948 | | 3,536 (25×) | | **25×** | `tools/fir_ref.py` |
| Instruction self-test (`insn_check`) | every custom instruction once, against values from the Python golden models | | | | | correctness only: 11 checks PASS, `SELFTEST OK` | Python golden models |

And the hardware loop on its own (`hwloop_test`): a 3-instruction loop body run 100 times takes 599 cycles with `bne` and 302 with `lp.setup`. The 2 cycles saved per pass are the branch's flushed fetches.

FIR has no separate DOT4 column: `fir_fast.c` applies DOT4 and the hardware loop in one step.

## Why the speedups differ so much

- **MNIST and matvec gain the most from DOT4 (74× and 89×).** `__mulsi3` loops once per bit of its second operand, up to the highest 1 bit. In the plain MNIST and matvec code that operand is a signed int8 weight (`lb`). A negative weight is sign-extended to 32 bits, so about half the multiplies take the full 32 passes. `dot4` replaces four of them with one instruction.
- **The convolution gains less (16–21× with DOT4, 21–27× with the loop).** In `conv.c` the loop operand of `__mulsi3` is the pixel (0..127, at most 7 bits), and 81% of the pixels are 0, which cost one pass. So the plain baseline is cheap, and it changes with the amount of ink: 184,000 to 237,000 cycles. The fast versions take the same time on every image (8,879 cycles with the loop). Also, a 3-weight row fills only 3 of dot4's 4 lanes. See `docs/conv.md`.
- **The hardware loop roughly halves the time where the loop body is short** (MNIST 74× → 147×). There a `bne` and its 2 flushed cycles were a large part of every pass. In the convolution the body is longer (19 instructions for 2 outputs), so the gain is smaller (18× → 23×).
- **Zero-skip is the digit-specific step.** It only helps because MNIST digits are mostly background. Its cost is about 3,452 + 193 × (non-zero words) cycles.

## On the board

| Program | Ran on the FPGA | Same cycles as simulation |
|---|---|---|
| MNIST (`mnist_demo`) | Yes, the mini-demo bitstream, 23–24 Oct | Yes (e.g. image 9 with the buttons: 7-seg `90015031`, the simulated count) |
| matvec, FIR, hardware loop | Yes, the week-3 menu bitstream, 23 Oct (keys 5, 6, 3) | Yes, for the menu build. The menu links all tests into one program, so its numbers differ by a few cycles from the stand-alone programs above (matvec loop 1,484, FIR 86,950 / 3,540). Compare like with like |
| self-test (`insn_check`) | Not as its own program yet. Keys 1–4 of the menu (counters, dot4, hwloop, nn_ops) test the same instructions on the board | |
| 3×3 convolution (`conv_fast`) | Yes, conv_fast bitstream, 3 Nov (images 0, 3, 9) | Yes |
