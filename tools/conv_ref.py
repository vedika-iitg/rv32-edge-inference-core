#!/usr/bin/env python3
"""conv_ref.py - Python model of the 3x3 convolution layer (week 4, Bhuvana).

The same layer as sw/include/conv.h, run by sw/tests/conv.c (plain RV32I) and
sw/tests/conv_fast.c (DOT4, hardware loop, rqrelu). Prints the checksum the
board / simulation must print for one of the 10 built-in test images.

    python3 tools/conv_ref.py 0          -> conv CHECK=XXXXXXXX  (image 0)
    python3 tools/conv_ref.py 3 --art    -> the same + the picture

The layer:
  - input: built-in MNIST test image n (28x28, pixels 0..127), read straight
    from sw/include/mnist_images.h, so no dataset is needed
  - one 3x3 filter K (a Laplacian edge detector, x15), no padding, so the
    output is 26x26: acc[r][c] = sum K[i][j] * x[r+i][c+j]
  - requantise + ReLU exactly like the rqrelu instruction (docs/isa.md):
    out = clamp(((acc << 4) * 16384) >> 24, 0, 127), arithmetic shift.
    With M = 16384 = 2^14 that is exactly clamp(acc >> 6, 0, 127), which is
    what the plain C versions compute (a shift, no multiply). Python's >> on
    a negative int rounds toward minus infinity, like >>> in the hardware
  - CHECK: rotate left by 1 and xor each output byte, row by row (as fir_ref)
"""
import os
import re
import sys

K = [[-15, -15, -15],
     [-15, 120, -15],
     [-15, -15, -15]]
SHIFT, M = 4, 16384                     # rqrelu: (acc << 4) * 16384 >> 24 = acc >> 6
N_IN, N_OUT = 28, 26


def load_images():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                        "..", "sw", "include", "mnist_images.h")
    text = open(path).read()
    body = text[text.index("IMAGES["):text.index("};")]
    words = [int(w, 16) for w in re.findall(r"0x([0-9a-fA-F]{8})u", body)]
    pixels = []
    for w in words:                     # little-endian: byte 0 = first pixel
        pixels += [(w >> (8 * k)) & 0xFF for k in range(4)]
    return [pixels[n * 784:(n + 1) * 784] for n in range(len(pixels) // 784)]


def rqrelu(acc):
    return min(max(((acc << SHIFT) * M) >> 24, 0), 127)


def conv(x):
    out = []
    for r in range(N_OUT):
        for c in range(N_OUT):
            acc = sum(K[i][j] * x[(r + i) * N_IN + c + j] for i in range(3) for j in range(3))
            out.append(rqrelu(acc))
    return out


def checksum(out):
    check = 0
    for v in out:
        check = (((check << 1) | (check >> 31)) & 0xFFFFFFFF) ^ v
    return check


ART = " .:-=+*#%@"                          # 0..127 -> 10 levels, same as conv.h


def art(x, out):
    """input on the left, output on the right, one row lower (the 3x3 window's centre)"""
    lines = []
    for r in range(N_IN):
        left = "".join(ART[(v * 10) >> 7] for v in x[r * N_IN:(r + 1) * N_IN])
        if 1 <= r <= N_OUT:
            right = "".join(ART[(v * 10) >> 7] for v in out[(r - 1) * N_OUT:r * N_OUT])
        else:
            right = ""
        lines.append(left + " | " + right)
    return "\n".join(lines)


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    n = int(args[0]) if args else 0
    images = load_images()
    if not 0 <= n < len(images):
        sys.exit(f"image must be 0..{len(images) - 1}")
    out = conv(images[n])
    if "--art" in sys.argv:
        print(art(images[n], out))
        print(f"non-zero outputs: {sum(v > 0 for v in out)}/676, largest {max(out)}")
    print(f"conv CHECK={checksum(out):08X}")
