# Week 2 Board Bring-up Log (Milestone 4)

**Target Hardware:** Digilent Nexys A7-100T (`xc7a100tcsg324-1`)  
**Core Configuration:** 50 MHz system clock generated via on-chip MMCM (from 100 MHz board oscillator), 16 KiB IMEM, 64 KiB DMEM  
**UART Configuration:** 115200 baud, 8N1 (clock divisor = 434 at 50 MHz)  
**Diagnostics:**
- `LED[15]`: Exception indicator (illegal instruction / misaligned fetch)
- `LED[14]`: Bus error indicator (unmapped MMIO access)
- `LED[13:0]`: Program counter bits `[15:2]`
- `7-Segment`: 8-digit multiplexed display mapped to `0xA0000000`

---

## 1. Summary of Board Test Results

| Program | Description | Expected Terminal Output | Expected 7-Segment | Actual Terminal Output | Actual 7-Segment | Status |
|---|---|---|---|---|---|---|
| `hello` | UART echo & 7-seg character display | `hello`, then echo typed characters | Hex ASCII of last key (e.g. `00000041` for 'A') | `hello` followed by echo of `A` | `00000041` | PASS |
| `rv32i_test` | RV32I 28-instruction self-test suite | `RV32I OK 28/28` | `0000C0DE` | `RV32I OK 28/28` | `0000C0DE` (appears as `COdE` on display) | PASS |
| `memtest` | 64 KiB DMEM test (word & subword access) | `memtest: words ...` then `MEM OK (0000003E KB)` | `6400003E` | `memtest: words 0x0000005C-0x0000FC00`<br>`MEM OK (0000003E KB)` | `6400003E` | PASS |
| `matvec` | Int8 matrix-vector multiplication baseline | `matvec CHECK=43ABBE90` | `43ABBE90` | `matvec CHECK=43ABBE90` | `43ABBE90` (appears as `43AbbE90` on display) | PASS |
| `fir` | 8-tap FIR filter baseline (64 samples) | `fir CHECK=C9FFF16C` | `C9FFF16C` | `fir CHECK=C9FFF16C` | `C9FFF16C` | PASS |

---

## 2. Detailed Program Logs

### 2.1 `hello`
- **Purpose:** Verifies bidirectional UART transmission/reception and basic MMIO writes to the 7-segment display.
- **Expected Terminal Output:**
  ```text
  hello
  ```
  Followed by echoing characters typed in the serial console.
- **Expected 7-Segment Display:** `000000xx` (hex ASCII code of last typed character, e.g., `00000041` for `'A'`).
- **Actual Terminal Output:**
  ```text
  Connected to COM6
  Received: b'hello\r\n'
  Sent: A
  Received after sending A: b'A'
  ```
- **Actual 7-Segment Display:**
  ```text
  00000041
  ```
- **Verification Notes:**
  - Verified from video `IMG_0790.MOV`.
  - UART connected at 115200 on COM6; core transmitted `hello\r\n` and echoed back `'A'`.
  - 7-segment display showed `00000041` (ASCII hex for `'A'`).
  - LED 15 (exception) and LED 14 (bus error) were verified OFF during the test.

---

### 2.2 `rv32i_test`
- **Purpose:** Comprehensive self-test covering 28 RV32I base instructions (ALU operations, shifts, branches, jumps, byte/halfword loads/stores).
- **Expected Terminal Output:**
  ```text
  RV32I OK 28/28
  ```
- **Expected 7-Segment Display:** `0000C0DE`
- **Actual Terminal Output:**
  ```text
  RV32I OK 28/28
  ```
- **Actual 7-Segment Display:**
  ```text
  0000C0DE
  ```
- **Verification Notes:**
  - Verified from photo `IMG_0792.HEIC` (Hasini, task H8).
  - Terminal confirmed `RV32I OK 28/28` and 7-segment display showed `0000C0DE` (appears as `COdE` on display).
  - LED 15 (exception) and LED 14 (bus error) were verified OFF during the test.

---

### 2.3 `memtest`
- **Purpose:** Tests the 64 KiB data memory (DMEM) implemented in FPGA Block RAM (RAMB36E1), testing walking bit patterns and subword byte/halfword writes and sign extensions.
- **Expected Terminal Output:**
  ```text
  memtest: words ...
  MEM OK (0000003E KB)
  ```
- **Expected 7-Segment Display:** `6400003E` (`64` on high digits, `003E` hex = 62 KiB tested on low digits)
- **Actual Terminal Output:**
  ```text
  Listening to FPGA on COM6...
  memtest: words 0x0000005C-0x0000FC00
  MEM OK (0000003E KB)
  ```
- **Actual 7-Segment Display:**
  ```text
  6400003E
  ```
- **Verification Notes:**
  - Verified from video `IMG_0794.MOV`.
  - Terminal confirmed memory test passed across `0x0000005C`-`0x0000FC00` reporting `MEM OK (0000003E KB)`.
  - 7-segment display showed `6400003E`.
  - LED 15 (exception) and LED 14 (bus error) were verified OFF during the test.

---

### 2.4 `matvec`
- **Purpose:** Baseline software execution of a 32x32 matrix-vector multiplication using plain RV32I instructions.
- **Expected Terminal Output:**
  ```text
  matvec CHECK=43ABBE90
  ```
- **Expected 7-Segment Display:** `43ABBE90`
- **Actual Terminal Output:**
  ```text
  matvec CHECK=43ABBE90
  ```
- **Actual 7-Segment Display:**
  ```text
  43ABBE90
  ```
- **Verification Notes:**
  - Verified from video `IMG_0799.MOV`.
  - Terminal output confirmed `matvec CHECK=43ABBE90`.
  - 7-segment display showed `43ABBE90` (appears as `43AbbE90` on display).
  - LED 15 (exception) and LED 14 (bus error) were verified OFF during the test.

---

### 2.5 `fir`
- **Purpose:** Baseline software execution of an 8-tap FIR filter over 64 input samples using plain RV32I instructions.
- **Expected Terminal Output:**
  ```text
  fir CHECK=C9FFF16C
  ```
- **Expected 7-Segment Display:** `C9FFF16C`
- **Actual Terminal Output:**
  ```text
  Listening to FPGA on COM6...
  fir CHECK=C9FFF16C
  ```
- **Actual 7-Segment Display:**
  ```text
  C9FFF16C
  ```
- **Verification Notes:**
  - Evidence from photo `IMG_0810.HEIC` shows terminal output `fir CHECK=C9FFF16C`.
  - 7-segment display verified showing `C9FFF16C`.
  - LED 15 (exception) and LED 14 (bus error) were verified OFF during the test.

---

## 3. Evidence

Videos and photographs documenting the Week 2 Nexys A7 hardware board tests:

- **Google Drive Folder:** [Week 2 Board Test Videos and Photos](https://drive.google.com/drive/folders/1a1fdvrG7h0TnWfr13_nSFN2rtjc8xeE4?usp=drive_link)
  - URL: `https://drive.google.com/drive/folders/1a1fdvrG7h0TnWfr13_nSFN2rtjc8xeE4?usp=drive_link`

### Files in Folder
- `IMG_0790.MOV` (Video recording)
- `IMG_0792.HEIC` (Photo capture)
- `IMG_0794.MOV` (Video recording)
- `IMG_0799.MOV` (Video recording)
- `IMG_0810.HEIC` (Photo capture)

---

## Week 3: 23 Oct 2026 (custom instructions on the FPGA = milestone M5)

**Build.** main at `a59242e`, program `week3/board-hex/menu`. Clock 50 MHz,
WNS +0.592 ns. 2,467 LUT, 6 DSP48, 20 RAMB36 (docs/reports/week3_*.txt).

| Menu key | Terminal | 7-seg | Same as simulation? | Who |
|---|---|---|---|---|
| 1 counters | 7 PASS lines, `COUNTERS OK` | `C0C0C0C0` | yes | Vedika Gaonkar |
| 2 dot4 | `edge cases done`, `random done`, `dot4 retired=223`, `DOT4 OK` | `D07400DF` | yes | Vedika Gaonkar |
| 3 hwloop | `hw loop cycles=302`, `bne cycles=599`, `HWLOOP OK` | `100F0000` | yes | Vedika Gaonkar |
| 4 nn_ops | 28 PASS lines, `NN_OPS OK` | `00090000` | yes | Vedika Gaonkar |
| 5 matvec | plain 193726 / dot4 2170 / dot4+loop 1484 cycles, speedup dot4 89.3x, dot4+loop 130.5x, `MATVEC OK` | `0000087A` | yes | Vedika Gaonkar |
| 6 fir | plain 86950 / dot4+loop 3540 cycles, `CHECK=C9FFF16C`, speedup=25x, `FIR OK` | `00000DD4` | yes | Vedika Gaonkar |
| 7 image_echo + send_image.py | `image_echo ready`, digit 7 drawn back, `nonzero_words=45/196` | `0000002D` | yes | Vedika Gaonkar |
| 8 mnist (t) | 10 lines: plain ≈3869994 / dot4 52262 cycles, speedup=74x, image 8 digit 6 (label 5), `MNIST OK` | `9000CC26` | yes | Vedika Gaonkar |

Videos: [Week 3 Board Test Videos and Photos](https://drive.google.com/drive/folders/1IF13W2BSdlAKA6pJe0IW1S9PB4ShQnci?usp=drive_link)
- `WhatsApp Image 2026-10-23 at 2.24.42 PM.jpeg` (Key 1: counters)
- `WhatsApp Image 2026-10-23 at 2.27.08 PM.jpeg` (Key 2: dot4)
- `WhatsApp Image 2026-10-23 at 2.27.08 PM (1).jpeg` (Key 3: hwloop)
- `WhatsApp Image 2026-10-23 at 2.29.45 PM.jpeg` (Key 5: matvec)
- `WhatsApp Image 2026-10-23 at 2.32.11 PM.jpeg` (Key 6: fir)
- `WhatsApp Video 2026-10-23 at 2.57.53 PM.mp4` (Key 7: image_echo + send_image.py)
- `WhatsApp Image 2026-10-23 at 3.00.18 PM.jpeg` (Key 8: mnist)
- `WhatsApp Image 2026-10-23 at 3.07.30 PM.jpeg` (Key 4: nn_ops - 28 PASS lines, `NN_OPS OK`, 7-seg `00090000`)

---

## Week 4: 3 Nov 2026 (3×3 convolution on the FPGA = milestone M8)

**What was tested:** `sw/tests/conv_fast.c` + `conv_fast_asm.S`. One 3×3 convolution layer (Laplacian filter, requantise + ReLU) on a built-in MNIST test image, run three ways and timed: plain RV32I, DOT4, and DOT4 + hardware loop + rqrelu. The hardware is the same as the mini-demo bitstream; only the program in the BRAMs changed. Program hex = `make -C sw conv_fast` on `main` at `2a9b537`.

**Build (Vivado 2025.2, 50 MHz):** WNS +0.818 ns, WHS +0.133 ns, 0 failing endpoints, 0 unrouted nets (same logic as the mini-demo build, +0.858 ns there).

**Set-up:** terminal at 115200 on the board's COM port, then type one digit 0-9.

**Expected:** the counters count clock cycles, so each number must equal the RTL simulation exactly. The 7-segment display shows the CHECK, which must equal `python3 tools/conv_ref.py <digit>`.

| Key | Expected plain / DOT4 / loop cycles (simulation) | Expected CHECK = 7-seg | Seen on the FPGA | Status |
|---|---|---|---|---|
| 0 | 203,373 / 11,109 / 8,879 | `DE850083` | same cycles, same CHECK, `CONV OK` | PASS |
| 3 | 237,038 / 11,078 / 8,879 | `00954DAE` | same cycles, same CHECK, `CONV OK` | PASS |
| 9 | 228,293 / 11,093 / 8,879 | `7104EFA2` | same cycles, same CHECK, `CONV OK` | PASS |

Keys 1, 2, 4-8 were not run on the board; their simulated values are in `docs/conv.md`. Speedup on the board: 203,373 / 8,879 = 23× on image 0 (DOT4 alone 18×). The loop version takes 8,879 cycles on every image, while the plain version depends on the amount of ink.

`CONV OK` means all three versions gave the same 676 output bytes. Each run also prints the input and the filtered output as text pictures.

**Who:** Vedika Gaonkar.

**Evidence:** photo or video of the terminal and the 7-segment display: https://drive.google.com/drive/folders/1iKmUh-V9huVY7JdHNd4SzwPRE6iSVxc5?usp=drive_link
