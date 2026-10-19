# NeuroRV Memory Map

**Status:** Proposed for Milestone 2; hardware integration and validation pending.

## 1. Overview

This document defines the proposed address map for the NeuroRV RV32 processor and its memory-mapped peripherals.

The instruction and data memories use separate buses, so their address ranges may overlap. Peripheral addresses are proposed and must match the implementation in the MMIO decoder and peripheral modules.

## 2. Address Map

| Region | Base Address | Size | Access | Description |
|---|---:|---:|---|---|
| Instruction memory (IMEM) | `0x00000000` | 16 KiB | Fetch/read | Program instructions |
| Data memory (DMEM) | `0x00000000` | 64 KiB | Read/write | Data, constants, stack |
| UART | `0x90000000` | Register block | Read/write | Serial communication |
| Seven-segment display | `0xA0000000` | Register block | Write | Display output |
| Reserved | `0x80000000` | TBD | — | Reserved for future use |

**Important:** IMEM and DMEM share the same numerical base address because they are intended to use separate instruction and data buses. This must be confirmed against the processor integration.

Peripheral register-block sizes and the reserved region's size are not yet finalized.

## 3. UART Registers

UART registers use byte addresses. Software should use volatile 32-bit accesses unless the hardware interface specifies otherwise.

| Offset | Address | Access | Description |
|---|---|---|---|
| `0x00` | `0x90000000` | Write | Transmit data; low 8 bits contain the byte |
| `0x04` | `0x90000004` | Read | Status: bit 0 = transmitter ready; bit 1 = receive data available; bit 2 = RX overrun (sticky: a byte arrived before the previous byte was read) |
| `0x08` | `0x90000008` | Read | Received byte in bits 7:0 |

The proposed UART configuration is 115200 baud, 8 data bits, no parity, and 1 stop bit (8N1). The baud-rate configuration must match the UART RTL and core clock.

### UART usage

1. Poll the status register until bit 0 indicates that the transmitter is ready.
2. Write the byte to the transmit register.
3. To receive a byte, poll status bit 1 until data is available.
4. Read the receive register to obtain the byte.

### Done in Week 2

- **MMIO decoder read path:** `rsel_uart_q` in `rtl/soc.v` registers the UART read selection to align peripheral read data with the writeback (WB) stage, matching Block RAM read timing.
- **UART RX and STATUS/RXDATA:** Implemented memory-mapped UART with receive buffering, `STATUS` register (`bit 0` transmitter ready, `bit 1` receive data available, and sticky `bit 2` RX overrun), and `RXDATA` register at offset `+0x8` (reading clears `rx_valid`).
- **8-digit 7-segment display:** Implemented 8-digit multiplexed common-anode display driver refreshing at approximately 95 Hz (`2^17` cycles per digit switch).

## 4. Seven-Segment Display

The proposed display register base address is `0xA0000000`.

The proposed VALUE register at `0xA0000000` controls eight hexadecimal digits, with digit 0 (the rightmost digit) using bits 3:0. The register layout is provisional and must be confirmed against the implemented peripheral RTL before software relies on it.
## 5. Memory Access Rules

- All addresses are byte addresses.
- Software should use `volatile` accesses for memory-mapped peripheral registers.
- Peripheral accesses must be routed to the correct device by the data-memory/MMIO decoder.
- Unmapped accesses should have defined behavior in the hardware integration; this behavior remains to be specified.
- The actual instruction-memory and data-memory sizes must match the linker script and implemented memories.

## 6. Related ISA Counters

The following CSR addresses are **control and status register (CSR) addresses**, not MMIO addresses:

| CSR | Address | Description |
|---|---|---|
| `cycle` | `0xC00` | Cycle counter |
| `instret` | `0xC02` | Retired-instruction counter |
| `hpmcounter3` | `0xC03` | DOT4 instruction counter |

See [`isa.md`](isa.md) for the instruction-set and counter details.

## 7. Validation Checklist

Before treating this map as final:

- [ ] Confirm the separate IMEM and DMEM address spaces and their sizes.
- [ ] Confirm peripheral base addresses with the MMIO decoder.
- [ ] Confirm UART register offsets and read/write semantics against the UART peripheral RTL.
- [ ] Define the seven-segment register layout.
- [ ] Specify behavior for unmapped addresses.
- [ ] Verify that the linker script uses the implemented memory layout.
- [ ] Run the relevant software and hardware tests after integration.
