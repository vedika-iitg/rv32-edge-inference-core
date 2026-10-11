#!/usr/bin/env python3
"""rv32_iss.py - tiny instruction-set simulator for the NeuroRV core.

Runs imem.hex / dmem.hex exactly as the hardware would load them, prints
anything written to the UART, and reports cycles-free instruction counts.
It is the "expected answer" for processor-level tests: if the Verilog core
and this script disagree on a register or memory value, the core is wrong
(or docs/isa.md is ambiguous).

Implements RV32I (no AUIPC, FENCE or ECALL, like the course core), the
NeuroRV custom-0 / custom-1 instructions and rdcycle/rdinstret, following
docs/isa.md.

usage: python3 rv32_iss.py imem.hex dmem.hex [--max N] [--rx "bytes to receive"]
"""
import argparse

M32 = 0xFFFFFFFF


def s32(x):
    x &= M32
    return x - (1 << 32) if x & 0x80000000 else x


def s8(x):
    x &= 0xFF
    return x - 256 if x & 0x80 else x


def s16(x):
    x &= 0xFFFF
    return x - 65536 if x & 0x8000 else x


def load_hex(path):
    return [int(line, 16) for line in open(path) if line.strip()]


class Core:
    def __init__(self, imem, dmem, rx=b""):
        self.imem = imem
        self.dmem = bytearray()
        for w in dmem:
            self.dmem += w.to_bytes(4, "little")
        self.x = [0] * 32
        self.pc = 0
        self.instret = 0
        self.uart_out = bytearray()
        self.rx = bytearray(rx)
        self.seg = 0
        self.loop = None          # (count, start, end) while a hardware loop is active

    # ---- data memory + MMIO (docs/memory_map.md) ----
    def load(self, addr, size, signed):
        addr &= M32
        if addr >> 16 == 0x9000:
            off = addr & 0xFFFF
            if off == 4:
                v = 1 | (2 if self.rx else 0)        # tx always ready in simulation
            elif off == 8:
                v = self.rx.pop(0) if self.rx else 0
            else:
                v = 0
        elif addr >> 16 == 0x0000:
            v = int.from_bytes(self.dmem[addr:addr + size], "little")
        else:
            raise RuntimeError(f"load from unmapped address {addr:#010x} at pc {self.pc:#x}")
        if signed:
            v = {1: s8, 2: s16, 4: s32}[size](v)
        return v & M32

    def store(self, addr, size, value):
        addr &= M32
        if addr >> 16 == 0x9000:
            if addr & 0xFFFF == 0:
                self.uart_out.append(value & 0xFF)
        elif addr >> 16 == 0xA000:
            self.seg = value & M32
        elif addr >> 16 == 0x0000:
            self.dmem[addr:addr + size] = (value & ((1 << (8 * size)) - 1)).to_bytes(size, "little")
        else:
            raise RuntimeError(f"store to unmapped address {addr:#010x} at pc {self.pc:#x}")

    def step(self):
        ins = self.imem[self.pc >> 2]
        op = ins & 0x7F
        rd = (ins >> 7) & 31
        f3 = (ins >> 12) & 7
        rs1 = (ins >> 15) & 31
        rs2 = (ins >> 20) & 31
        f7 = ins >> 25
        a, b = self.x[rs1], self.x[rs2]
        imm_i = s32(ins) >> 20
        imm_s = ((s32(ins) >> 25) << 5) | rd
        imm_b = ((s32(ins) >> 31) << 12) | (((ins >> 7) & 1) << 11) | (((ins >> 25) & 0x3F) << 5) | (((ins >> 8) & 0xF) << 1)
        imm_j = ((s32(ins) >> 31) << 20) | (((ins >> 12) & 0xFF) << 12) | (((ins >> 20) & 1) << 11) | (((ins >> 21) & 0x3FF) << 1)
        nxt = self.pc + 4
        res = None

        if op == 0x37:                                   # LUI
            res = ins & 0xFFFFF000
        elif op == 0x6F:                                 # JAL
            res, nxt = self.pc + 4, self.pc + imm_j
        elif op == 0x67:                                 # JALR
            res, nxt = self.pc + 4, (a + imm_i) & ~1
        elif op == 0x63:                                 # BRANCH
            take = {0: a == b, 1: a != b, 4: s32(a) < s32(b), 5: s32(a) >= s32(b),
                    6: a < b, 7: a >= b}[f3]
            if take:
                nxt = self.pc + imm_b
        elif op == 0x03:                                 # LOAD
            size, signed = {0: (1, 1), 1: (2, 1), 2: (4, 1), 4: (1, 0), 5: (2, 0)}[f3]
            res = self.load(a + imm_i, size, signed)
        elif op == 0x23:                                 # STORE
            self.store(a + imm_s, {0: 1, 1: 2, 2: 4}[f3], b)
        elif op in (0x13, 0x33):                         # OP-IMM / OP
            y = imm_i & M32 if op == 0x13 else b
            sh = y & 31
            if f3 == 0:
                res = a - y if (op == 0x33 and f7 == 0x20) else a + y
            elif f3 == 1:
                res = a << sh
            elif f3 == 2:
                res = int(s32(a) < s32(y))
            elif f3 == 3:
                res = int(a < (y & M32))
            elif f3 == 4:
                res = a ^ y
            elif f3 == 5:
                res = (s32(a) >> sh) if (ins >> 30) & 1 else (a >> sh)
            elif f3 == 6:
                res = a | y
            else:
                res = a & y
        elif op == 0x0B and f7 == 0:                     # custom-0
            if f3 == 0:                                  # dot4
                acc = self.x[rd]
                res = acc + sum(s8(a >> (8 * i)) * s8(b >> (8 * i)) for i in range(4))
            elif f3 == 1:                                # rqrelu
                res = max(0, min(127, (s32(a) * s32(b)) >> 24))
            elif f3 == 2:                                # relu
                res = 0 if s32(a) < 0 else a
            elif f3 == 3:                                # argmax
                cur = self.x[rd]
                res = ((a & 0xFFFF) << 16 | (b & 0xFFFF)) if s16(a) > s16(cur >> 16) else cur
            else:
                raise RuntimeError(f"illegal custom-0 funct3 {f3} at pc {self.pc:#x}")
        elif op == 0x2B and f3 == 0 and f7 == 0:         # lp.setup
            self.loop = (a, self.pc + 4, b) if a > 0 else None
        elif op == 0x73 and f3 == 2 and rs1 == 0:        # csrrs rd, csr, x0
            csr = ins >> 20
            res = {0xC00: self.instret, 0xC02: self.instret, 0xC03: 0}.get(csr)
            if res is None:
                raise RuntimeError(f"illegal CSR {csr:#x} at pc {self.pc:#x}")
        else:
            raise RuntimeError(f"illegal instruction {ins:#010x} at pc {self.pc:#x}")

        if res is not None and rd:
            self.x[rd] = res & M32

        # hardware loop: after the last body instruction, jump back count-1 times
        if self.loop and self.pc == self.loop[2] and nxt == self.pc + 4:
            count, start, end = self.loop
            if count > 1:
                self.loop = (count - 1, start, end)
                nxt = start
            else:
                self.loop = None

        self.instret += 1
        self.pc = nxt & M32


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("imem")
    ap.add_argument("dmem")
    ap.add_argument("--max", type=int, default=1_000_000, help="instruction limit")
    ap.add_argument("--rx", default="", help="bytes the UART will receive")
    args = ap.parse_args()

    c = Core(load_hex(args.imem), load_hex(args.dmem), args.rx.encode())
    for _ in range(args.max):
        before = c.pc
        c.step()
        if c.pc == before:                               # "j ." = program finished
            break
    print(f"UART output : {c.uart_out.decode(errors='replace')!r}")
    print(f"7-segment   : {c.seg:#010x}")
    print(f"a0          : {s32(c.x[10])}")
    print(f"instructions: {c.instret}  (stopped at pc {c.pc:#x})")


if __name__ == "__main__":
    main()
