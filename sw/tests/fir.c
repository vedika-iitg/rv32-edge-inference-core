/*
 * fir.c - 8-tap FIR filter in PLAIN RV32I (Yukta, week 2).
 * y[n] = sum_k h[k] * x[n-k], int8 samples and taps, 32-bit sums.
 * The inner loop has a fixed trip count (8 taps), which is exactly what the
 * hardware loop (lp.setup) removes the branch from in week 3; this plain
 * version is the "before" number. tools/fir_ref.py prints the expected CHECK.
 */
#include <stdint.h>
#include "mmio.h"

#define TAPS 8
#define N    64

static const int8_t h[TAPS] = {3, -5, 12, 31, 31, 12, -5, 3};   /* low-pass, symmetric */
static int8_t  x[N + TAPS - 1];                                 /* TAPS-1 zeros of history first */
static int32_t y[N];

static void puthex(uint32_t v)
{
    for (int i = 28; i >= 0; i -= 4) uart_putc("0123456789ABCDEF"[(v >> i) & 0xF]);
}

int main(void)
{
    /* a square wave with a little ramp on it: period 16 samples */
    for (int n = 0; n < N; n++)
        x[n + TAPS - 1] = (int8_t)(((n & 8) ? 60 : -60) + (n & 7));

    for (int n = 0; n < N; n++) {
        int32_t acc = 0;
        for (int k = 0; k < TAPS; k++)
            acc += h[k] * x[n + TAPS - 1 - k];
        y[n] = acc;
    }

    uint32_t check = 0;
    for (int n = 0; n < N; n++) check = (check << 1 | check >> 31) ^ (uint32_t)y[n];
    uart_puts("fir CHECK="); puthex(check); uart_puts("\r\n");
    SEG_VALUE = check;
    return 0;
}
