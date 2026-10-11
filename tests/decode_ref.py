#!/usr/bin/env python3
"""decode_ref.py - golden model of the NeuroRV decoder additions.

decode(word) returns the decoder outputs that rtl/if_id.v must produce for
the new instructions, following docs/isa.md. Running this file:
  1. checks the encodings against the words GNU objdump produced (isa.md section 6),
  2. writes tests/vectors/decode_vectors.hex for the decoder testbench:
         instruction_word expected_flags
     where expected_flags bit 0 = dot4, 1 = rqrelu, 2 = relu, 3 = argmax,
     4 = lp_setup, 5 = csr_read, 6 = illegal, 7 = reads_rd (third read port).
"""
import os
import random

OP_CUSTOM0, OP_CUSTOM1, OP_SYSTEM = 0x0B, 0x2B, 0x73
COUNTER_CSRS = {0xC00, 0xC02, 0xC03}
FLAG_BITS = ["dot4", "rqrelu", "relu", "argmax", "lp_setup", "csr_read", "illegal", "reads_rd"]


def r_type(opcode, funct3, rd, rs1, rs2, funct7=0):
    return (funct7 << 25) | (rs2 << 20) | (rs1 << 15) | (funct3 << 12) | (rd << 7) | opcode


def decode(word):
    """Decoder flags for one instruction. Only the NeuroRV opcodes are modelled;
    any other opcode returns no flags (the base RV32I decoder handles it)."""
    op = word & 0x7F
    f3 = (word >> 12) & 7
    f7 = word >> 25
    rs1 = (word >> 15) & 31
    d = dict.fromkeys(FLAG_BITS, 0)
    if op == OP_CUSTOM0:
        name = {0: "dot4", 1: "rqrelu", 2: "relu", 3: "argmax"}.get(f3)
        if name and f7 == 0:
            d[name] = 1
            d["reads_rd"] = int(name in ("dot4", "argmax"))
        else:
            d["illegal"] = 1
    elif op == OP_CUSTOM1:
        if f3 == 0 and f7 == 0:
            d["lp_setup"] = 1
        else:
            d["illegal"] = 1
    elif op == OP_SYSTEM:
        if f3 == 2 and rs1 == 0 and (word >> 20) in COUNTER_CSRS:
            d["csr_read"] = 1
        else:
            d["illegal"] = 1
    return d


def pack_flags(d):
    return sum(d[name] << i for i, name in enumerate(FLAG_BITS))


# words produced by riscv64-unknown-elf-as for the same assembly (docs/isa.md section 6)
OBJDUMP_WORDS = {
    "dot4 a0,a1,a2":   (0x00C5850B, r_type(OP_CUSTOM0, 0, 10, 11, 12)),
    "rqrelu a0,a1,a2": (0x00C5950B, r_type(OP_CUSTOM0, 1, 10, 11, 12)),
    "relu a0,a1":      (0x0005A50B, r_type(OP_CUSTOM0, 2, 10, 11, 0)),
    "argmax a0,a1,a2": (0x00C5B50B, r_type(OP_CUSTOM0, 3, 10, 11, 12)),
    "lp.setup a1,a2":  (0x00C5802B, r_type(OP_CUSTOM1, 0, 0, 11, 12)),
    "rdcycle a0":      (0xC0002573, (0xC00 << 20) | (2 << 12) | (10 << 7) | OP_SYSTEM),
}


def main():
    for asm, (gnu, ours) in OBJDUMP_WORDS.items():
        assert gnu == ours, f"{asm}: objdump {gnu:#010x} vs model {ours:#010x}"
    print(f"encodings match objdump for {len(OBJDUMP_WORDS)} instructions")

    rng = random.Random(2202)
    words = [w for w, _ in OBJDUMP_WORDS.values()]
    for op in (OP_CUSTOM0, OP_CUSTOM1):                     # every funct3, legal and illegal
        for f3 in range(8):
            words.append(r_type(op, f3, rng.randrange(32), rng.randrange(32), rng.randrange(32)))
        words.append(r_type(op, 0, 1, 2, 3, funct7=0x20))   # bad funct7
    for csr in (0xC00, 0xC02, 0xC03, 0xC01, 0xB00, 0x300):  # valid and invalid CSRs
        words.append((csr << 20) | (2 << 12) | (5 << 7) | OP_SYSTEM)
    words.append((0xC00 << 20) | (1 << 15) | (2 << 12) | (5 << 7) | OP_SYSTEM)  # rs1 != x0
    for _ in range(1000):                                   # random words in our opcodes
        words.append((rng.getrandbits(25) << 7) | rng.choice([OP_CUSTOM0, OP_CUSTOM1, OP_SYSTEM]))

    out = os.path.join(os.path.dirname(__file__), "vectors", "decode_vectors.hex")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w") as f:
        for w in words:
            f.write(f"{w:08x} {pack_flags(decode(w)):08x}\n")
    print(f"wrote {len(words)} cases to {out}")


if __name__ == "__main__":
    main()
