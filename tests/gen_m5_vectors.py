#!/usr/bin/env python3
"""gen_m5_vectors.py - test vectors for the requantise/ReLU and ARGMAX units,
computed by Bhuvana's golden models in m5_golden.py (repo root).

Writes (one case per line, hex):
  tests/vectors/rqrelu_vectors.hex   acc  m  expected      rqrelu rd, rs1=acc, rs2=m
  tests/vectors/relu_vectors.hex     x  expected           relu   rd, rs1=x
  tests/vectors/argmax_vectors.hex   cur  score  idx  expected
        one ARGMAX step: cur = old rd = {max_val[15:0], max_idx[15:0]}

The multiplier m is a SIGNED 16-bit value (rs2[15:0]); see docs/isa.md and
the requantise section of the week 2 guide. Our network uses m = 9252.
Fixed seed, so the files are identical on every run.
  python3 tests/gen_m5_vectors.py
"""
import os
import random
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from m5_golden import requant_relu          # noqa: E402  (Bhuvana's golden model)

M_NET, S = 9252, 24
OUT = os.path.join(os.path.dirname(__file__), "vectors")


def u32(x):
    return x & 0xFFFFFFFF


def s16(x):
    x &= 0xFFFF
    return x - 0x10000 if x & 0x8000 else x


def argmax_step(cur, score, idx):
    """isa.md: if int16(score) > int16(cur[31:16]) then rd = {score[15:0], idx[15:0]}"""
    if s16(score) > s16(cur >> 16):
        return ((score & 0xFFFF) << 16) | (idx & 0xFFFF)
    return cur


def main():
    rng = random.Random(2202)
    os.makedirs(OUT, exist_ok=True)

    # ---- rqrelu: edge cases from docs/isa.md, then random ----
    edge = [0, -1, 1, -1000, 100000, 2**31 - 1, -2**31,
            (128 << S) // M_NET, (128 << S) // M_NET + 1,      # around the 127/128 clamp
            (127 << S) // M_NET, (127 << S) // M_NET + 1,
            (1 << S) // M_NET, (1 << S) // M_NET + 1]          # around output 0 -> 1
    cases = [(a, M_NET) for a in edge]
    cases += [(a, m) for a in (2**31 - 1, -2**31, 12345) for m in (32767, -32768, -1, 0, 1)]
    for _ in range(10000):
        a = rng.choice([rng.randint(-2**31, 2**31 - 1), rng.randint(-300000, 300000)])
        m = M_NET if rng.random() < 0.5 else rng.randint(-32768, 32767)
        cases.append((a, m))
    with open(os.path.join(OUT, "rqrelu_vectors.hex"), "w") as f:
        for a, m in cases:
            f.write(f"{u32(a):08x} {u32(m):08x} {requant_relu(a, m, S):08x}\n")

    # ---- relu ----
    xs = [0, 1, -1, 2**31 - 1, -2**31] + [rng.randint(-2**31, 2**31 - 1) for _ in range(1000)]
    with open(os.path.join(OUT, "relu_vectors.hex"), "w") as f:
        for x in xs:
            f.write(f"{u32(x):08x} {u32(max(x, 0)):08x}\n")

    # ---- argmax steps: ties, all-negative, the -32768 start value, random ----
    start = 0x80000000                                    # value -32768, index 0
    steps = [(start, -32768, 0), (start, -32767, 3), (0x00050002, 5, 7), (0x00050002, 6, 7),
             (0xFFF60001, -10, 4), (0xFFF60001, -9, 4)]
    for _ in range(10000):
        cur = (rng.getrandbits(16) << 16) | rng.randrange(10)
        steps.append((cur, rng.randint(-32768, 32767), rng.randrange(10)))
    with open(os.path.join(OUT, "argmax_vectors.hex"), "w") as f:
        for cur, sc, ix in steps:
            # rs1 may carry garbage in bits 31:16; the unit must ignore it
            rs1 = (rng.getrandbits(16) << 16) | (sc & 0xFFFF)
            f.write(f"{cur:08x} {rs1:08x} {ix:08x} {argmax_step(cur, sc, ix):08x}\n")

    print(f"wrote {len(cases)} rqrelu, {len(xs)} relu and {len(steps)} argmax cases to {OUT}")


if __name__ == "__main__":
    main()
