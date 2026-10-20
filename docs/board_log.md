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
