#!/usr/bin/env python3
"""Generate deterministic DOT4 test vectors for the Verilog testbench."""

import random
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "model"))

from dot4_ref import EDGE_CASES, dot4_ref, pack4

SEED = 2202
RANDOM_CASES = 10_000
OUTPUT = ROOT / "tests" / "vectors" / "dot4_vectors.hex"


def as_hex32(value):
    return f"{value & 0xFFFFFFFF:08x}"


def main():
    rng = random.Random(SEED)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)

    rows = []

    # Include all golden edge cases first.
    for _name, acc, a_lanes, b_lanes, expected in EDGE_CASES:
        a_word = pack4(a_lanes)
        b_word = pack4(b_lanes)
        actual = dot4_ref(acc, a_word, b_word)
        assert actual == expected, f"Edge-case mismatch: {_name}"
        rows.append((acc, a_word, b_word, expected))

    # Then add deterministic random cases.
    for _ in range(RANDOM_CASES):
        acc = rng.randint(-(2**31), 2**31 - 1)
        a_lanes = [rng.randint(-128, 127) for _ in range(4)]
        b_lanes = [rng.randint(-128, 127) for _ in range(4)]
        a_word = pack4(a_lanes)
        b_word = pack4(b_lanes)
        expected = dot4_ref(acc, a_word, b_word)
        rows.append((acc, a_word, b_word, expected))

    with OUTPUT.open("w", encoding="ascii", newline="\n") as file:
        for acc, a_word, b_word, expected in rows:
            file.write(
                f"{as_hex32(acc)} {as_hex32(a_word)} "
                f"{as_hex32(b_word)} {as_hex32(expected)}\n"
            )

    print(f"Generated {len(rows)} DOT4 vectors: {OUTPUT}")
    print(f"Edge cases: {len(EDGE_CASES)}; random cases: {RANDOM_CASES}")


if __name__ == "__main__":
    main()
