#!/usr/bin/env python3
"""bin2hex.py - turn a raw binary into a $readmemh file.

One 32-bit little-endian word per line, padded with zeros to DEPTH words,
so it can be loaded with:  $readmemh("imem.hex", mem);

usage: python3 bin2hex.py input.bin output.hex DEPTH_IN_WORDS
"""
import sys

def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    src, dst, depth = sys.argv[1], sys.argv[2], int(sys.argv[3])
    data = open(src, "rb").read()
    data += b"\x00" * (-len(data) % 4)          # pad to a whole word
    words = [int.from_bytes(data[i:i + 4], "little") for i in range(0, len(data), 4)]
    if len(words) > depth:
        sys.exit(f"{src}: {len(words)} words do not fit in {depth}-word memory")
    words += [0] * (depth - len(words))
    with open(dst, "w") as f:
        f.writelines(f"{w:08x}\n" for w in words)
    print(f"{dst}: {len(data) // 4} words used of {depth}")

if __name__ == "__main__":
    main()
