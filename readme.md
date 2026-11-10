# NeuroRV: a RISC-V core specialised for edge neural-network inference

[![Verilog](https://img.shields.io/badge/HDL-Verilog-brightgreen)](https://en.wikipedia.org/wiki/Verilog)
[![ISA](https://img.shields.io/badge/ISA-RV32I%20%2B%20custom--0%2Fcustom--1-blue)](docs/isa.md)
[![Board](https://img.shields.io/badge/Board-Nexys%20A7--100T-orange)](https://digilent.com/reference/programmable-logic/nexys-a7/start)
[![Clock](https://img.shields.io/badge/Clock-50%20MHz-lightgrey)](docs/reports/demo_timing_50mhz.txt)
[![Tests](https://img.shields.io/badge/check__all-24%20PASS-success)](tools/check_all.sh)

We took the course's 3-stage pipelined RV32I processor and turned it into **NeuroRV**, a processor built for running a small int8 neural network. We added new instructions for the network's maths (`dot4`, `rqrelu`, `relu`, `argmax`), a zero-overhead **hardware loop** (`lp.setup`), and **performance counters** that measure every result we quote.

The main workload is handwritten-digit recognition (MNIST, 784-32-10 int8 MLP, 97.0% accuracy). On the Nexys A7 at 50 MHz:

| | Plain RV32I | + `dot4` | + hardware loop, `rqrelu`, `argmax` | + zero-skip |
|---|---|---|---|---|
| Cycles for one digit (test image 0) | 3,870,049 | 52,312 | 26,341 | **12,136** |
| Speedup | 1× | 74× | 147× | **319×** |
| Time at 50 MHz | 77.4 ms | 1.05 ms | 0.53 ms | 0.24 ms |

Every hardware answer (the digit, all 32 hidden values and all 10 scores) is bit-for-bit identical to our Python golden model: 100 of 100 MNIST test images match on the board. The whole design uses **2,498 LUTs** (3.9% of the XC7A100T).

A second workload, a **3×3 convolution** (edge filter over an image), goes from 203,373 to 8,879 cycles (23×), also on the FPGA.

> CS2202L Hardware Lab, IIT Guwahati, 2026. Group 05. Course project under Prof. Lokesh Siddhu.

---

## Contents

1. [Demo in one paragraph](#demo-in-one-paragraph)
2. [Architecture](#architecture)
3. [Custom ISA extension](#custom-isa-extension)
4. [Hardware modules and owners](#hardware-modules-and-owners)
5. [Results](#results)
6. [FPGA resources and timing](#fpga-resources-and-timing)
7. [Repository layout](#repository-layout)
8. [Build, simulate and run on the board](#build-simulate-and-run-on-the-board)
9. [Running the demo](#running-the-demo)
10. [Key design decisions](#key-design-decisions)
11. [Known limitations](#known-limitations)
12. [Team](#team)

---

## Demo in one paragraph

Someone draws a digit on a web page (**NeuroRV Studio**, `demo/studio/`), holds one up to the laptop webcam, or picks an MNIST sample. The page converts it to 28×28 pixels the way MNIST was made and sends 785 bytes to the board over USB-UART at 115200 baud (about 68 ms). The core classifies it with four engines in turn, each timed by our cycle counter. The 7-segment display shows the predicted digit and the cycle count (e.g. `7 0026341`), the LEDs show a confidence bar, and the page shows the scores, the 32 hidden neurons and a race between the four engines. Without a laptop, the board's switches pick one of 10 built-in images and the buttons run it.

---

## Architecture

![Top-level SoC](docs/figures/Fig1_top_level.png)

*Figure 1: the system on chip. Drawn from the RTL on `main`.*

```mermaid
graph LR
    PC[Laptop: NeuroRV Studio] -- USB-UART 115200 --> UART
    subgraph FPGA[Nexys A7-100T, 50 MHz from MMCM]
        subgraph CORE[NeuroRV core: 3-stage pipeline]
            IF[IF + ID<br/>neurorv_decode<br/>hw_loop_unit] --> EX[EX<br/>ALU, dot4_unit,<br/>requant_relu, relu,<br/>argmax, perf_counters]
            EX --> WB[MEM + WB]
            WB -. WB to EX bypass .-> EX
        end
        IMEM[IMEM 16 KB BRAM] --> IF
        WB <--> DEC[mmio_decoder]
        DEC <--> DMEM[DMEM 64 KB BRAM]
        DEC <--> UART[uart_peripheral<br/>uart_tx / uart_rx]
        DEC --> SEG[seven_seg_peripheral]
        DEC <--> IO[board_io<br/>LEDs, switches, buttons]
    end
```

### Pipeline

The base is the course's 3-stage in-order RV32I pipeline:

| Stage | File | What happens |
|---|---|---|
| 1. IF + ID | `rtl/core/IF_ID.v` | PC goes to the instruction BRAM; the word is decoded, and `neurorv_decode` marks our custom instructions with 7 control bits |
| 2. EX | `rtl/core/execute.v` | Registers are **read here**, operands go through the bypass, the ALU and our new units compute, branches are decided, `lp.setup` arms the loop unit |
| 3. MEM + WB | `rtl/core/wb.v` | Stores (byte enables), loads (sign/zero extension), register write. MEM and WB are in the same cycle |

Facts measured with `counters_test.c` (also on the board):

- **CPI 1** when nothing goes wrong.
- **No load-use stall.** The data BRAM read is registered, so a loaded value reaches WB in time to be forwarded to the next instruction in EX. The **WB→EX bypass** is the only forwarding path.
- **A taken branch or jump costs 2 cycles**: the two instructions already fetched are squashed. A not-taken branch costs nothing.
- **`rqrelu` takes 2 cycles**: an `ex_busy` signal holds fetch and ID/EX for one cycle and sends a bubble to WB.

![Pipeline block diagram](docs/figures/Architecture_IF_ID_EX_MEM_WB.png)

*Figure 2: IF, ID, EX, MEM and WB as separate blocks with every pipeline-register signal labelled.*

![Pipeline timing](docs/figures/pipeline_timing.png)

*Figure 3: 27 cycles of a real whole-SoC simulation: a load used by `dot4` in the next cycle through the bypass (red arrows), `lp.setup` and a zero-cost jump back, the `rqrelu` hold cycle, and a taken branch with 2 squashed slots.*

### What we added to the lab pipeline

| Added part | Where | What it does |
|---|---|---|
| Custom decode hook-up | `IF_ID.v` → ID/EX | 7 control bits (`dot4, rqrelu, relu, argmax, lp_setup, csr_read, valid`) travel with the instruction |
| Third register read port + bypass | `pipeline.v` | `dot4` and `argmax` read the old value of `rd` as an accumulator ([docs/third_read_port.md](docs/third_read_port.md)) |
| EX result mux | `execute.v` | Picks ALU / DOT4 / rqrelu / relu / argmax / CSR result |
| `ex_busy` hold | `pipeline.v`, `wb.v`, `soc.v` | Holds the pipeline one cycle for the 2-cycle `rqrelu` |
| Fetch-PC priority | `pipeline.v` | Next PC = taken branch target > hardware-loop start > PC+4 |
| Retire signal | `pipeline.v` → `perf_counters` | An instruction is counted only if it is real, not stalled, not squashed and EX is not busy |

### Memory map

| Address | Device |
|---|---|
| `0x0000_0000` | IMEM (16 KB, instruction bus) and DMEM (64 KB, data bus) |
| `0x9000_0000` | UART: +0 TX data, +4 status, +8 RX data |
| `0xA000_0000` | 7-segment display, 8 hex digits |
| `0xB000_0000` | Board I/O: +0 LEDs, +4 switches, +8 buttons, +C pressed bits (write 1 to clear) |

Full map: [docs/memory_map.md](docs/memory_map.md).

---

## Custom ISA extension

RISC-V reserves opcodes for custom extensions. We use custom-0 (`0x0B`) and custom-1 (`0x2B`), plus standard CSR reads for the counters. Full encoding and per-instruction cycle costs: [docs/isa.md](docs/isa.md).

| Instruction | Opcode / funct3 | Semantics | Cycles |
|---|---|---|---|
| `dot4 rd, rs1, rs2` | custom-0 / 000 | `rd += a0·b0 + a1·b1 + a2·b2 + a3·b3` (rs1, rs2 = four signed int8 each) | 1 |
| `rqrelu rd, rs1, rs2` | custom-0 / 001 | `rd = clamp((rs1 × rs2[15:0]) >>> 24, 0, 127)`: requantise + ReLU | 2 |
| `relu rd, rs1` | custom-0 / 010 | `rd = max(rs1, 0)` | 1 |
| `argmax rd, rs1, rs2` | custom-0 / 011 | One step of "keep the larger score and its index", packed in `rd` | 1 |
| `lp.setup rs1, rs2` | custom-1 | Repeat the following instructions up to address `rs2`, `rs1` times, with no branch | 1, then **0** per jump back |
| `rdcycle`, `rdinstret`, `csrr 0xC03` | SYSTEM, CSRs `0xC00`, `0xC02`, `0xC03` | Cycle, instructions-retired and dot4 counters | 1 |

In C the instructions are emitted with GCC's `.insn` directive through macros in [`sw/include/neurorv.h`](sw/include/neurorv.h), so no compiler changes are needed.

Hardware-loop rules: one level (not nested), body of at least 3 instructions, a count of 0 runs the body once. Unused encodings of our opcodes raise the exception signal (LED15). Spec: [docs/hwloop_spec.md](docs/hwloop_spec.md).

---

## Hardware modules and owners

The lab pipeline files (`IF_ID.v`, `execute.v`, `wb.v`, `pipeline.v`, `memory.v`) grew from the course labs that all five of us did, so they belong to the whole team. The new hardware is divided as follows. Each owner explains these modules in the viva and writes about the main one in their individual report.

| Member | Main module | Also owns |
|---|---|---|
| **Vedika** | `dot4_unit` (4 DSP48 multipliers, 1 cycle) + its integration: decode flag, third read port with bypass, EX result mux | `board_io`, `soc` |
| **Yukta** | `hw_loop_unit` + its integration: `lp.setup` decode, arming in EX, fetch-PC priority | |
| **Bhuvana** | `requant_relu` (2-cycle, 2 DSP48) + `relu_unit` + `argmax_unit` | `seven_seg_peripheral`, `uart_peripheral` |
| **Hasini** | `neurorv_decode` + `perf_counters` | `mmio_decoder` |
| **Vidhathri** | `uart_tx` + `uart_rx` (115200 8N1 state machines) | |

| Module | File | Key facts |
|---|---|---|
| dot4_unit | `rtl/dot4_unit.v` | Four signed 8×8 multiplies + sum + accumulate in one EX cycle. 10,010 test vectors |
| hw_loop_unit | `rtl/hw_loop_unit.v` | Compares the **fetch** PC with the loop end, so the jump back costs 0 cycles (a `bne` costs 3) |
| requant_relu, relu_unit | `rtl/requant_relu.v` | 32×16 multiply, `>>> 24`, clamp 0..127. Two cycles because a one-cycle version missed the 20 ns budget. 11,042 + 1,012 vectors |
| argmax_unit | `rtl/argmax_unit.v` | Running maximum and its index. 10,006 vectors |
| neurorv_decode | `rtl/neurorv_decode.v` | Recognises custom-0/custom-1, outputs 7 control bits. 1,031 vectors |
| perf_counters | `rtl/perf_counters.v` | 32-bit cycle, instret and dot4 counters (CSRs 0xC00, 0xC02, 0xC03) |
| uart_tx, uart_rx, uart_peripheral | `rtl/uart_*.v` | 434 clocks per bit at 50 MHz; RX samples mid-bit; sticky overrun bit |
| mmio_decoder, soc | `rtl/mmio_decoder.v`, `rtl/soc.v` | Device select from the top address bits; device reads pre-muxed so DMEM sees one 2-way mux (critical path) |
| seven_seg_peripheral | `rtl/seven_seg_peripheral.v` | 8 digits, scanned |
| board_io | `rtl/board_io.v` | 2-FF synchronisers, ~1.3 ms debounce, write-1-to-clear pressed bits |
| top_fpga | `rtl/top_fpga.v` | MMCM 100 → 50 MHz, reset held until lock |

Software: Bhuvana (model, training, golden models, weight export), Yukta (`tools/` scripts, MNIST assembly layers), Hasini (`mnist_demo.c` four engines, speedup table), Vidhathri (convolution programs, `crt0`/linker, memory map, board logs), Vedika (repo, Vivado builds, board sessions, Studio page).

---

## Results

All numbers are clock cycles read from our own counter. The counter counts the same cycles in simulation and on the FPGA, so the same program and input give the same number on both. Source: [docs/speedup_table.md](docs/speedup_table.md) and [docs/board_log.md](docs/board_log.md).

### Five benchmark programs

| Program | Plain RV32I | `dot4` | + hardware loop | Best | Checked against | On the FPGA |
|---|---|---|---|---|---|---|
| MNIST 784-32-10 (`mnist_demo`, image 0) | 3,870,049 | 52,312 (74×) | 26,341 (147×) | **12,136 (319×)** with zero-skip; ~280× average over images 0–99 | Python model | Yes, 23–24 Oct |
| Matrix × vector 16×64 (`matvec_dot4`) | 193,726 | 2,170 (89×) | 1,468 (132×) | **132×** | `tools/matvec_ref.py` | Yes, menu build, 23 Oct |
| 3×3 convolution 28×28 (`conv_fast`, image 0) | 203,373 | 11,109 (18×) | 8,879 (23×) | **23×** (21–27× over 10 images) | `tools/conv_ref.py` | Yes, 3 Nov (images 0, 3, 9) |
| FIR 8 taps × 64 (`fir_fast`) | 86,948 | | 3,536 (25×) | **25×** | `tools/fir_ref.py` | Yes, menu build, 23 Oct |
| Instruction self-test (`insn_check`) | 11 checks, `SELFTEST OK` | | | correctness | Python golden models | Simulation as its own program; the same instructions are tested on the board by menu keys 1–4 |

Hardware loop alone (`hwloop_test`): a 3-instruction body run 100 times takes **599 cycles with `bne`** and **302 with `lp.setup`** (on the FPGA).

The menu bitstream links several tests into one program, so its numbers differ by a few cycles from the stand-alone programs (e.g. matvec 1,484, FIR 86,950 / 3,540).

### Where the speedup comes from

- **Plain → `dot4` (74×).** RV32I has no multiply instruction, so each plain multiply is a call to libgcc's `__mulsi3`, which loops once per bit (32 passes for a negative weight). One `dot4` does four multiply-adds in one cycle.
- **`dot4` → hardware loop (147×).** The loop's `bne` and its 2 squashed fetches disappear; `rqrelu` and `argmax` replace short software sequences.
- **Zero-skip (319× on image 0).** 81% of MNIST pixels are zero. The program lists the non-zero 4-pixel words and computes only those, using `dot4` and the hardware loop (`layer1_sparse` in `sw/tests/mnist_demo_asm.S`). This is a **software** optimisation on top of our hardware, not a separate hardware unit. Cost ≈ 3,452 + 193 × (non-zero words) cycles.
- **Why the convolution gains less.** Its plain version multiplies by a pixel (at most 7 bits, mostly zero), so the baseline is already cheap; a 3-weight kernel row fills only 3 of the 4 `dot4` lanes.

### Correctness

- `tools/check_all.sh`: **24 PASS, 0 FAIL** on `main` (unit testbenches + whole-SoC C programs).
- Unit test vectors, 0 mismatches: DOT4 10,010; rqrelu 11,042; relu 1,012; argmax 10,006; decoder 1,031.
- MNIST test images 0–99 on the board: hardware equals Python **100/100**. The model itself is right on 98 (images 8 and 61 are wrong in Python too).

---

## FPGA resources and timing

Vivado, Nexys A7-100T (XC7A100T-1CSG324), demo build, 50 MHz. Reports: [`docs/reports/`](docs/reports).

| Resource | Used | Available | % |
|---|---|---|---|
| LUTs | 2,498 | 63,400 | 3.9% |
| Flip-flops | 1,743 | 126,800 | 1.4% |
| Block RAM (36 Kb) | 20 | 135 | 14.8% |
| DSP48 | 6 (4 `dot4` + 2 `rqrelu`) | 240 | 2.5% |

**Timing met at 50 MHz:** WNS +0.858 ns, WHS +0.133 ns, 0 failing endpoints (conv_fast build: WNS +0.818 ns).

**Critical path:** DMEM load → SoC read mux → WB→EX bypass → DOT4 DSP multipliers → result register, about 19.2 of 20 ns. In words: "load a value and use it in a `dot4` in the very next cycle" is the slowest thing the core does. The design failed timing at 100 MHz (WNS −2.023 ns), so `top_fpga.v` generates 50 MHz with an MMCM.

---

## Repository layout

```
.
├── rtl/
│   ├── core/              # lab pipeline: IF_ID.v, execute.v, wb.v, pipeline.v, opcode.vh
│   ├── dot4_unit.v        # new hardware ...
│   ├── hw_loop_unit.v
│   ├── requant_relu.v     # + relu_unit
│   ├── argmax_unit.v
│   ├── neurorv_decode.v   # + neurorv_ops.vh
│   ├── perf_counters.v
│   ├── uart_tx.v  uart_rx.v  uart_peripheral.v
│   ├── mmio_decoder.v  seven_seg_peripheral.v  board_io.v
│   ├── memory.v           # IMEM 16 KB + DMEM 64 KB, $readmemh
│   ├── soc.v              # core + memories + devices
│   └── top_fpga.v         # board top: MMCM 50 MHz, reset, pins
├── constraints/nexys_a7.xdc
├── tb/                    # unit testbenches + tb_soc.v (whole system with simulated UART, switches, buttons)
├── sw/
│   ├── crt0.S  link.ld  Makefile  bin2hex.py
│   ├── include/           # neurorv.h (.insn macros), mmio.h, model and image headers
│   └── tests/             # C/asm programs: mnist_demo, matvec_dot4, conv_fast, fir_fast, insn_check, menu, ...
├── tools/                 # check_all.sh, run_soc.sh, mnist_100.sh, *_ref.py golden models, send_image.py, uart_listen.py
├── demo/                  # NeuroRV Studio web page (demo/studio/) and demo README
├── docs/                  # isa.md, memory_map.md, hwloop_spec.md, third_read_port.md, conv.md,
│                          # speedup_table.md, board_log.md, reports/ (Vivado), timing/, figures/
├── train_mnist_int8.py    # model training + int8 quantisation
├── export_weights_hex.py  pack_weights_dot4.py  exported_weights/
├── tests/                 # vector generators and test vectors for the unit testbenches
├── milestone1/            # week-1 UART hello bring-up
└── rtl_draft/             # early drafts, not used in builds
```

---

## Build, simulate and run on the board

### Prerequisites

- **RISC-V GCC**: `riscv-none-elf-gcc` (xPack) or `riscv64-unknown-elf-gcc`. Flags: `-march=rv32i_zicsr -mabi=ilp32 -O2 -ffreestanding`.
- **Icarus Verilog** (`iverilog`, `vvp`) for simulation; GTKWave optional.
- **Python 3** with `numpy` (golden models, `send_image.py`); `pyserial` for the terminal tools. Training (`train_mnist_int8.py`) needs only numpy.
- **Vivado** (we used 2025.2) for synthesis and the bitstream.
- On Windows, run the shell scripts from WSL or Git Bash. If `check_all.sh` stops early, your checkout has CRLF line endings: strip them locally with `sed -i 's/\r$//' tools/*.sh`.

### 1. Compile a program

```bash
make -C sw mnist_demo                          # -> sw/build/mnist_demo/imem.hex + dmem.hex
make -C sw mnist_demo CROSS=riscv-none-elf-    # xPack toolchain
```

The Makefile refuses any program containing AUIPC, because the base core does not implement it.

### 2. Simulate

```bash
sh tools/check_all.sh            # every unit testbench + whole-SoC C programs, prints PASS/FAIL
sh tools/run_soc.sh hello        # one program on the whole SoC in Icarus (tb/tb_soc.v)
sh tools/mnist_100.sh ~/mnist.npz # MNIST test images 0-99 in simulation against the Python model (~40 s per 10)
```

### 3. Build the bitstream

1. New Vivado project for `xc7a100tcsg324-1`.
2. Design sources: every `.v` and `.vh` in `rtl/` and `rtl/core/` (not `rtl_draft/`). Top module: `top_fpga`.
3. Add `sw/build/<program>/imem.hex` and `dmem.hex` (they become the initial BRAM contents through `$readmemh`).
4. Constraints: `constraints/nexys_a7.xdc`.
5. Synthesis → implementation → check **WNS ≥ 0** → generate bitstream.

The program is part of the bitstream, so a different program needs a new build. If the Vivado GUI loses track of a finished implementation run, `open_checkpoint <project>.runs/impl_1/top_fpga_routed.dcp` then `write_bitstream` in the Tcl console works.

### 4. Program the board

Hardware Manager → Open Target → Auto Connect → Program Device. The core starts at PC 0 when the MMCM locks. CPU RESET restarts the core but does **not** reload memory; only reprogramming does.

---

## Running the demo

Full instructions: [demo/README.md](demo/README.md).

**Laptop (web page).** Program the board with the `mnist_demo` bitstream, then:

```bash
cd demo/studio
python -m http.server 8000       # Windows: py -m http.server 8000
```

Open http://localhost:8000 in **Chrome or Edge** (Web Serial), press **Connect FPGA** and pick the board's COM port. Draw a digit, use the webcam, pick a sample, or press **Run 100 test images**. **Practice mode** runs the page without a board.

**Terminal only.**

```bash
python tools/send_image.py COM5 --index 7      # send MNIST test image 7
python tools/uart_listen.py COM5               # watch the board's output
python tools/uart_listen.py COM5 --send 3      # send a key (e.g. menu or conv_fast), then keep listening
```

**Board only.**

| Control | Action |
|---|---|
| SW3–SW0 | Built-in test image 0–9 |
| SW5–SW4 | Engine: 00 plain, 01 `dot4`, 10 + hardware loop, 11 + zero-skip |
| BTNC | Run the selected image on the selected engine |
| BTNR | Race: run all four engines in turn, 1.5 s each |
| 7-seg | Predicted digit + 7-digit cycle count |
| LED13–LED0 | Confidence bar (best minus second-best score) |
| LED15 / LED14 | Exception / bus error |
| SW15 up | LEDs show the PC (debug) |

**Convolution.** Program the `conv_fast` bitstream, press keys 0–9 in a terminal: it prints the input and the filtered image as text pictures with the cycle counts of all three versions, and shows the checksum on the 7-seg.

---

## Key design decisions

**New instructions inside the pipeline, not a coprocessor.** `dot4` runs in the EX stage like any ALU operation and reads its operands through the normal bypass. No MMIO handshakes, no data copies, and the compiler only needs `.insn` macros. The whole design is 2,498 LUTs.

**A third register read port.** `dot4` and `argmax` accumulate into `rd`, so they need the old value of `rd` as well as `rs1` and `rs2`. The third port has the same bypass as the other two, so back-to-back `dot4`s into one accumulator never read a stale value.

**Hardware loop decided at fetch.** The loop unit compares the PC being fetched with the loop end and redirects fetch to the loop start itself. The jump back costs 0 cycles, against 3 for a `bne` (1 + 2 squashed).

**Two-cycle `rqrelu` instead of a slower clock.** A one-cycle 32×16 multiply + shift + clamp did not fit in 20 ns. Registering the product and holding the pipeline for one cycle (`ex_busy`) costs 1 cycle per neuron and keeps 50 MHz for everything else.

**Multiply then shift, no divider.** Requantisation is `(sum × 9252) >>> 24`, one `rqrelu`. There is no divide in any timed code; `__udivsi3` is used only to print numbers in decimal.

**Measured, not estimated.** Every speedup comes from `rdcycle` on the same core. The counter counts in EX, where squashed instructions are already known, so they are never counted.

---

## Known limitations

- Runs at 50 MHz, not the board's 100 MHz; setup slack is under 1 ns, so any new EX-stage logic needs a fresh timing check.
- No M extension, AUIPC or interrupts (inherited from the course core).
- The hardware loop is one level deep.
- Programs are baked into the bitstream (`$readmemh`); there is no UART bootloader, so switching programs means switching bitstreams.
- After reset the instruction at address 0 enters EX twice and is counted twice by `instret`. Harmless because it is `lui gp` in `crt0`.
- Our network (784-32-10, 97.0%) is smaller than some published FPGA MNIST designs; the focus is the speedup of the processor, measured against the same core.

---

## Team

| Member | Role |
|---|---|
| **Vedika** | `dot4_unit` and the third read port; repo owner, Vivado builds, board sessions, Studio page |
| **Yukta** | Hardware loop and fetch-PC priority; block diagrams; `tools/` scripts and MNIST assembly |
| **Bhuvana** | Requantise/ReLU and argmax units; int8 model, training, Python golden models, weight export |
| **Hasini** | Custom decoder and performance counters; UART TX/RX design; four-engine `mnist_demo` |
| **Vidhathri** | UART TX/RX (report module), MMIO and SoC integration, convolution programs, `crt0`/linker, board logs |

CS2202L Hardware Lab, IIT Guwahati, 2026. Built on the course's 3-stage RV32I pipeline (instructor repo `Ritu235/3-Stage-Pipeline`).
