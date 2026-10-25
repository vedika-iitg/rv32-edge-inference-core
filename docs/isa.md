# NeuroRV instruction set (frozen for Milestone 2)

Base ISA: RV32I, as in the course core. Everything below is **added** on top of it.
Compile with `-march=rv32i_zicsr -mabi=ilp32` (the `_zicsr` part is only needed for the counter reads).

Changing anything in this file after the freeze needs a message to the whole group,
because the decoder (`rtl/if_id.v`), the C macros (`sw/include/neurorv.h`) and the
Python golden models all depend on it.

## 1. Opcode map

| Opcode (bits 6:0) | Name in the RISC-V spec | Used for |
|---|---|---|
| `0001011` (0x0B) | custom-0 | neural-network instructions (DOT4, RQRELU, RELU, ARGMAX) |
| `0101011` (0x2B) | custom-1 | hardware-loop setup |
| `1110011` (0x73) | SYSTEM | counter reads (`csrrs rd, csr, x0` only) |

The draft RTL used `0111011` and `0111010`. Those are not custom opcodes: `0111011` is the
standard OP-32 space and `0111010` ends in `10`, which means "compressed instruction",
so GCC's `.insn` cannot emit them. That is why the opcodes changed.

All new instructions are R-type:

```
 31      25 24  20 19  15 14  12 11   7 6      0
 | funct7  |  rs2 |  rs1 |funct3|  rd  | opcode |
```

## 2. custom-0: neural-network instructions (funct7 = `0000000`)

| funct3 | Mnemonic | Reads | Writes | Operation | Owner |
|---|---|---|---|---|---|
| `000` | `dot4 rd, rs1, rs2` | rs1, rs2, **rd** | rd | `rd = rd + a0*b0 + a1*b1 + a2*b2 + a3*b3`, where `ai = rs1[8i+7:8i]`, `bi = rs2[8i+7:8i]` as signed int8; lane 0 = bits 7:0; result wraps mod 2^32 | Vedika |
| `001` | `rqrelu rd, rs1, rs2` | rs1, rs2 | rd | `rd = clamp((int64(rs1) * int16(rs2[15:0])) >>> 24, 0, 127); arithmetic shift, rounds toward minus infinity; bits 31:16 of rs2 are ignored; for our network rs2 = 9252` | Bhuvana |
| `010` | `relu rd, rs1` | rs1 | rd | `rd = (rs1 < 0) ? 0 : rs1` (rs2 field is ignored; the assembler writes x0) | Bhuvana |
| `011` | `argmax rd, rs1, rs2` | rs1, rs2, **rd** | rd | `rd` holds `{max_val[15:0], max_idx[15:0]}`. If `int16(rs1[15:0]) > int16(rd[31:16])` then `rd = {rs1[15:0], rs2[15:0]}`, else `rd` is unchanged. Start with `rd = 0x80000000` (value -32768, index 0); the answer is `rd & 0xFFFF`. Strict `>` keeps the first index on a tie, matching `numpy.argmax` | Bhuvana |
| `100`-`111` | reserved | | | **illegal instruction** | |

Any funct7 other than `0000000` is an illegal instruction.

**Third read port.** `dot4` and `argmax` read the old value of `rd`. The register file
therefore needs a third read port addressed by `instruction[11:7]`, and that port needs
the same write-back bypass as rs1 and rs2 (see `docs/third_read_port.md`).

### Edge cases each golden model and testbench must cover

- dot4: all lanes (-128)×(-128); (-128)×127; lane isolation (only lane 3 non-zero); signs that cancel; accumulator overflow wrap (`0x7FFFFFFF + 4`). These are the 10 cases already in `model/dot4_ref.py`.
- rqrelu: negative sum gives 0; sum that saturates at 127; `rs1 = 0x7FFFFFFF` and `0x80000000`; exact boundary where the shifted value is 127 and 128.
- argmax: ties (first index wins); all-negative scores; the -32768 starting value.

## 3. custom-1: hardware-loop setup

| funct3 | Mnemonic | Reads | Writes | Operation | Owner |
|---|---|---|---|---|---|
| `000` | `lp.setup rs1, rs2` | rs1 = iteration count, rs2 = address of the **last** instruction of the loop body | nothing (rd field must be `x0`) | the body is the instructions from `PC_setup + 4` to `rs2`, and it runs `rs1` times | Yukta |
| others | reserved | | | **illegal instruction** | |

Full behaviour (count 0 and 1, branches inside the body, one level only) is in `docs/hwloop_spec.md`.

## 4. Counter reads (Zicsr, read-only)

Only `csrrs rd, csr, x0` (funct3 `010`, rs1 = x0) is supported. Any other CSR instruction,
or any other CSR address, is an illegal instruction.

| CSR | Address | Counts | C usage |
|---|---|---|---|
| `cycle` | `0xC00` | clock cycles since reset (low 32 bits; wraps after about 43 s at 100 MHz) | `rdcycle` pseudo-instruction |
| `instret` | `0xC02` | instructions retired (squashed instructions do not count) | `rdinstret` |
| `hpmcounter3` | `0xC03` | DOT4 instructions retired (Goal) | `csrr rd, 0xC03` |

We use the user-level read-only addresses (`0xC0x`) rather than the machine-level ones
(`0xB0x`) so that the standard `rdcycle`/`rdinstret` pseudo-instructions work from C.

## 5. Illegal instructions

Every encoding marked illegal above, plus anything the base decoder does not recognise,
must set the existing `exception`/illegal signal instead of silently writing 0 to `rd`.

## 6. Encoding examples (checked with GNU objdump)

| Assembly | Machine word |
|---|---|
| `dot4 a0, a1, a2` | `0x00C5850B` |
| `rqrelu a0, a1, a2` | `0x00C5950B` |
| `relu a0, a1` | `0x0005A50B` |
| `argmax a0, a1, a2` | `0x00C5B50B` |
| `lp.setup a1, a2` | `0x00C5802B` |
| `rdcycle a0` | `0xC0002573` |

## 7. Inside the core (week 3): what each instruction costs, measured

Measured with rdcycle on the full system in simulation (sw/tests/*_test.c);
the board gives the same counts.

| Instruction | Cycles in EX | Stall? | Measured by |
|---|---|---|---|
| any ALU op, load, store, `csrrs` (rdcycle/rdinstret) | 1 | no; a load result is used the next cycle through the WB bypass | counters_test |
| taken branch or jump | 1 + 2 flushed | the 2 wrong-path instructions are squashed | counters_test (5 cycles for rdinstret, j, rdcycle) |
| not-taken branch | 1 | no | counters_test |
| `dot4` | 1 | no; 8 back-to-back dot4 = 8 cycles | dot4_test |
| `rqrelu` | 2 | 1 hold cycle (`ex_busy`); 0 if squashed | nn_ops_test |
| `relu`, `argmax` | 1 | no | nn_ops_test |
| `lp.setup` | 1 | no; each jump back to the loop start costs 0 cycles (a `bne` costs 3) | hwloop_test (302 vs 599 cycles) |

Counting rule (rtl/core/pipeline.v): an instruction retires in EX when it is a
real instruction, the pipeline is not stalled, it is not squashed by a taken
branch and EX is not busy. Squashed instructions are never counted.
