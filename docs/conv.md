# The 3×3 convolution layer (week 4)

The fifth benchmark program of our abstract: one convolution layer, as in a small CNN, run three ways and timed. Files:

| File | What it is |
|---|---|
| `tools/conv_ref.py` | Python model: prints the CHECK every version must print (`--art` also draws the result) |
| `sw/include/conv.h` | The layer itself: kernel, requantise + ReLU, CHECK, text pictures |
| `sw/tests/conv.c` | Plain RV32I version (the baseline) |
| `sw/tests/conv_fast.c` + `conv_fast_asm.S` | Plain, DOT4 and DOT4 + hardware loop + rqrelu, timed one after the other |

## 1. What the layer computes

- **Input:** one of the 10 built-in MNIST test images (`mnist_images.h`): 28×28 pixels, 0..127.
- **Filter:** one 3×3 kernel, a Laplacian ×15:

  ```
  -15 -15 -15
  -15 120 -15
  -15 -15 -15
  ```

  It computes "how much brighter is this pixel than its 8 neighbours?" (120 = 8 × 15). It is large along the middle of a pen stroke and at corners, and 0 on flat areas. That is why the output looks like a thin version of the digit.
- **No padding:** the 3×3 window must fit inside the image, so the output is 26×26 = 676 values. Output (r, c) is centred on input pixel (r+1, c+1).
- **Sum:** acc = Σ K[i][j] · x[r+i][c+j], 9 multiply-adds. It stays between about −11,000 and +11,000 on our images.
- **Requantise + ReLU:** out = clamp(acc >> 6, 0, 127), so the output is again an int8 picture, ready for a next layer.
- **CHECK:** rotate left by 1 and xor each output byte, row by row. The same function is in C and in Python.

## 2. Requantise with `rqrelu` (Bhuvana's unit)

`rqrelu rd, rs1, rs2` computes clamp((rs1 × int16(rs2)) >> 24, 0, 127). Its largest gain is 32767 / 2²⁴ (about 1/512), which suits the MNIST sums (hundreds of thousands) but not ours: acc = 11,000 would give only 21. So the fast version shifts the sum left by 4 first and uses M = 16384 = 2¹⁴:

rqrelu(acc << 4, 16384) = clamp((acc · 2⁴ · 2¹⁴) >> 24, 0, 127) = clamp(acc >> 6, 0, 127)

That is bit for bit what the C versions compute with a shift. The hardware multiplies into 64 bits, so nothing overflows. `slli` + `rqrelu` replace the C version's shift, ReLU and clamp, and the two branches they need.

## 3. Using DOT4: the alignment problem

`dot4` multiplies 4 bytes of one word by 4 bytes of another. A 3-weight kernel row goes in one word with one lane set to 0, so **3 dot4 compute one output** (12 lanes for 9 weights).

The catch: output (r, c) needs pixels c, c+1, c+2 of a row as one word, but `lw` only loads from an address that is a multiple of 4. An image row is 28 bytes = 7 whole words, so word q holds pixels 4q..4q+3. Two tricks cover every c:

| Output column | Word that is loaded | Kernel lanes |
|---|---|---|
| c = 4q | word q of the image | 0–2 (lane 3 = 0) |
| c = 4q + 1 | the same word | 1–3 (lane 0 = 0) |
| c = 4q + 2 | word q of the copy shifted by 2 pixels | 0–2 |
| c = 4q + 3 | the same word of the copy | 1–3 |

- **Move the kernel, not the image.** Because the kernel row uses only 3 lanes, it can sit in lanes 0–2 or 1–3. So one loaded word gives two outputs. The two kernel words are `kw[i]` and `kw[i] << 8`.
- **One shifted copy for the other half.** Word q of the copy holds pixels 4q+2..4q+5. It is built from the image with halfword shifts, copy word k = (w[k] >> 16) | (w[k+1] << 16): 196 words, about 1,200 cycles, and it is included in the timed part.

`fir_fast.c` needed 4 copies of its input instead: its 8 taps fill two whole words, so there is no free lane to move them in.

## 4. The hardware-loop version (`conv_fast_asm.S`)

`conv_pairs` is called twice: on the image (columns 4q and 4q+1, 7 pairs per row) and on the copy (columns 4q+2 and 4q+3, 6 pairs per row). For each of the 26 rows, `lp.setup` runs this body 7 or 6 times:

```
lw t0 / lw t1 / lw t2        word q of rows r, r+1, r+2
addi a4                      next word
li a2, 0 / li s0, 0          two sums
dot4 × 6                     3 for the left output, 3 for the right one
slli × 2 / rqrelu × 2        requantise + ReLU
sb × 2                       store both outputs
addi a5                      (last instruction of the body) next pair
```

That is 19 instructions for 2 outputs, with no branch, about 21 cycles per pair because each `rqrelu` takes 2 cycles. Only the row loop uses `bne`: the hardware loop is one level only.

## 5. Results (RTL simulation, all 10 built-in images)

Every version gives the CHECK of `tools/conv_ref.py` on all 10 images.

| Image | plain | DOT4 | + loop + rqrelu | Speedup (DOT4 / loop) | CHECK |
|---|---|---|---|---|---|
| 0 | 203,373 | 11,109 | 8,879 | 18× / 23× | `DE850083` |
| 1 | 223,594 | 11,086 | 8,879 | 20× / 25× | `7BFB34EB` |
| 2 | 183,978 | 11,154 | 8,879 | 16× / 21× | `17793AED` |
| 3 | 237,038 | 11,078 | 8,879 | 21× / 27× | `00954DAE` |
| 4 | 206,358 | 11,088 | 8,879 | 19× / 23× | `7E178122` |
| 5 | 190,364 | 11,150 | 8,879 | 17× / 21× | `FDCBD439` |
| 6 | 211,758 | 11,079 | 8,879 | 19× / 24× | `2A6A9490` |
| 7 | 208,556 | 11,108 | 8,879 | 19× / 23× | `C01386A9` |
| 8 | 227,543 | 11,078 | 8,879 | 21× / 26× | `04777044` |
| 9 | 228,293 | 11,093 | 8,879 | 21× / 26× | `7104EFA2` |

The fast versions take almost the same time on every image. The hardware-loop version always takes exactly 8,879 cycles, because nothing in it depends on the pixel values. The plain version does depend on them (section 6), so the speedup goes from 21× to 27×.

## 6. Why the speedup is smaller than MNIST's (23× vs 147×)

1. **The plain baseline is cheaper per multiply.** libgcc's `__mulsi3` loops once per bit of its second operand. In `conv.c` that operand is the pixel (`lbu`, 0..127, at most 7 bits), and 81% of MNIST pixels are 0, which costs one pass. In the plain MNIST and matvec code it is a signed weight (`lb`), and a negative weight takes all 32 passes. So the plain convolution is about 33 cycles per multiply-add, and the plain MNIST about 150. That is also why the plain time changes with the amount of ink.
2. **Few multiply-adds per output.** Each output has only 9. The fixed work per output (two loads per pair, requantise, store) is a large part of the 21 cycles per pair.
3. **A free lane.** 3 dot4 do 12 lane products for 9 weights, so a quarter of the DOT4 work is multiplying by 0.

## 7. Questions to expect in the viva

- Why is the output 26×26 and not 28×28? What would padding change?
- Why do three `dot4` compute one output? What is in lane 3 of `kw[0]`, and in lane 0 of `kw[3]`?
- Why can't `lw` load pixels 1..4 of a row directly? How do the two kernels and the one copy get around that?
- Why the `<< 4` before `rqrelu`? Show that rqrelu(acc << 4, 16384) = clamp(acc >> 6, 0, 127).
- Why does the plain version's time depend on the image, while the hardware-loop version always takes 8,879 cycles?
- Why is the speedup 23× here and 147× for MNIST?
