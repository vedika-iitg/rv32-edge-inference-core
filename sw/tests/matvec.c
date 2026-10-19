/*
 * matvec.c - int8 matrix x vector in PLAIN RV32I (Vedika, week 2).
 * This is the baseline the DOT4 version will be compared with in week 3:
 * same data, same answer, but one dot4 instruction per 4 multiply-adds.
 *
 * y[r] = sum_c W[r][c] * x[c]  for a 16 x 64 int8 matrix (1,024 MACs).
 * The core has no multiply instruction, so every `*` here becomes a call to
 * libgcc's __mulsi3 (a shift-and-add loop): that is the cost DOT4 removes.
 * Data comes from a fixed pseudo-random generator, so Python can compute the
 * same checksum: tools/matvec_ref.py prints CHECK=...
 */
#include <stdint.h>
#include "mmio.h"

#define ROWS 16
#define COLS 64

static int8_t W[ROWS][COLS];
static int8_t x[COLS];
static int32_t y[ROWS];

/* Set in main, not with "= 2202" here: an initialised variable gets its
 * value only from the bitstream, and CPU RESET does not reload DMEM, so a
 * second run would start from the seed the first run left behind (seen on
 * the board on 18 Oct: a new CHECK after every reset). */
#define SEED0 2202u
static uint32_t seed;
static int8_t rnd8(void) /* xorshift32, low byte as int8 */
{
    seed ^= seed << 13;
    seed ^= seed >> 17;
    seed ^= seed << 5;
    return (int8_t)seed;
}

static void puthex(uint32_t v)
{
    for (int i = 28; i >= 0; i -= 4)
        uart_putc("0123456789ABCDEF"[(v >> i) & 0xF]);
}

int main(void)
{
    seed = SEED0;

    for (int r = 0; r < ROWS; r++)
        for (int c = 0; c < COLS; c++)
            W[r][c] = rnd8();
    for (int c = 0; c < COLS; c++)
        x[c] = rnd8();

    for (int r = 0; r < ROWS; r++)
    { /* the part we will time */
        int32_t acc = 0;
        for (int c = 0; c < COLS; c++)
            acc += W[r][c] * x[c];
        y[r] = acc;
    }

    uint32_t check = 0; /* order-sensitive checksum */
    for (int r = 0; r < ROWS; r++)
        check = (check << 1 | check >> 31) ^ (uint32_t)y[r];
    uart_puts("matvec CHECK=");
    puthex(check);
    uart_puts("\r\n");
    SEG_VALUE = check;
    return 0;
}
