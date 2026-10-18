#!/usr/bin/env python3
"""fir_ref.py - Python model of sw/tests/fir.c: prints the expected checksum."""
TAPS, N = 8, 64
h = [3, -5, 12, 31, 31, 12, -5, 3]
x = [0] * (TAPS - 1) + [((60 if n & 8 else -60) + (n & 7)) for n in range(N)]
y = [sum(h[k] * x[n + TAPS - 1 - k] for k in range(TAPS)) for n in range(N)]
check = 0
for v in y:
    check = (((check << 1) | (check >> 31)) & 0xFFFFFFFF) ^ (v & 0xFFFFFFFF)
print(f"CHECK={check:08X}")
