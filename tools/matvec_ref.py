#!/usr/bin/env python3
"""matvec_ref.py - Python model of sw/tests/matvec.c: prints the checksum the
board / simulation must print (same xorshift data, same order)."""
ROWS, COLS = 16, 64
seed = 2202


def rnd8():
    global seed
    seed ^= (seed << 13) & 0xFFFFFFFF
    seed ^= seed >> 17
    seed ^= (seed << 5) & 0xFFFFFFFF
    b = seed & 0xFF
    return b - 256 if b & 0x80 else b


W = [[rnd8() for _ in range(COLS)] for _ in range(ROWS)]
x = [rnd8() for _ in range(COLS)]
y = [sum(W[r][c] * x[c] for c in range(COLS)) for r in range(ROWS)]
check = 0
for v in y:
    check = (((check << 1) | (check >> 31)) & 0xFFFFFFFF) ^ (v & 0xFFFFFFFF)
print(f"CHECK={check:08X}")
