/*
 * conv.h - the 3x3 convolution layer shared by conv.c and conv_fast.c
 * (week 4, Bhuvana). tools/conv_ref.py is its Python model: change both
 * together, or the CHECK values stop matching.
 *
 * One convolution layer, as in a small CNN:
 *   input   a built-in MNIST test image (mnist_images.h): 28x28, pixels 0..127
 *   filter  one 3x3 kernel CONV_K, a Laplacian x15. It answers "how much
 *           brighter is this pixel than its 8 neighbours?", so it is large
 *           along the middle of a stroke and at corners, and 0 on flat areas
 *   output  26x26 (no padding: the 3x3 window must fit inside the image).
 *           acc = sum of the 9 products, then requantise + ReLU:
 *           out = clamp(acc >> 6, 0, 127)
 *
 * The fast version does the last step with ONE rqrelu instruction:
 *   rqrelu(acc << 4, 16384) = clamp(((acc << 4) * 2^14) >> 24, 0, 127)
 *                           = clamp(acc >> 6, 0, 127), bit for bit.
 * Why the << 4: rqrelu multiplies by a signed 16-bit M and then shifts right
 * by 24, so its largest gain is 32767 / 2^24 (about 1/512). Our sums are at
 * most about +-11,000, which would come out as 0..21. Shifting the sum left
 * by 4 first gives a gain of 1/64.
 *
 * No '*' in this file: RV32I has no multiply instruction, and every '*'
 * between two variables becomes a call to libgcc's __mulsi3.
 */
#ifndef CONV_H
#define CONV_H

#include <stdint.h>
#include "mmio.h"
#include "mnist_images.h"

#define CONV_IN    28                   /* input is 28x28 */
#define CONV_OUT   26                   /* output is 26x26 */
#define CONV_N     676                  /* outputs */
#define CONV_SHIFT 4                    /* rqrelu(acc << CONV_SHIFT, CONV_M) */
#define CONV_M     16384

static const int8_t CONV_K[3][3] = {
    {-15, -15, -15},
    {-15, 120, -15},
    {-15, -15, -15},
};

/* 10 grey levels for the text pictures, darkest first (as tools/conv_ref.py) */
static const char CONV_ART[11] = " .:-=+*#%@";

/* built-in image n (0..9): 196 words = 784 pixel bytes, row by row */
static inline const uint8_t *conv_image(int n)
{
    return (const uint8_t *)&IMAGES[(n << 7) + (n << 6) + (n << 2)];   /* n * 196 */
}

/* requantise + ReLU in plain C: the same value as rqrelu(acc << 4, 16384) */
static inline uint8_t conv_requant(int32_t acc)
{
    acc >>= 6;                          /* gcc: arithmetic shift for a signed int */
    if (acc < 0) return 0;
    if (acc > 127) return 127;
    return (uint8_t)acc;
}

/* rotate left by 1 and xor each output byte, row by row (as conv_ref.py) */
static inline uint32_t conv_check(const uint8_t *out)
{
    uint32_t check = 0;
    for (int i = 0; i < CONV_N; i++) check = (check << 1 | check >> 31) ^ out[i];
    return check;
}

/* one pixel as a character: level = v * 10 / 128, without a multiply */
static inline char conv_char(uint8_t v)
{
    return CONV_ART[((v << 3) + (v << 1)) >> 7];
}

/* the input (left) and the output (right) as text. Output row r is printed
 * next to input row r + 1: the centre of its 3x3 window */
static inline void conv_art(const uint8_t *x, const uint8_t *out)
{
    for (int r = 0; r < CONV_IN; r++, x += CONV_IN) {
        for (int c = 0; c < CONV_IN; c++) uart_putc(conv_char(x[c]));
        uart_puts(" | ");
        if (r >= 1 && r <= CONV_OUT) {
            for (int c = 0; c < CONV_OUT; c++) uart_putc(conv_char(out[c]));
            out += CONV_OUT;
        }
        uart_puts("\r\n");
    }
}

#endif /* CONV_H */
