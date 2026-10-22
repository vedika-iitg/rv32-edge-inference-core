/*
 * fir_fast.c - the 8-tap FIR of fir.c with DOT4 + the hardware loop
 * (week 3, Yukta), timed against the plain version with rdcycle.
 *
 * Why it is not just "put lp.setup on the tap loop": the plain loop calls
 * __mulsi3 for every tap, and a call leaves the loop body, which the
 * hardware loop does not allow (docs/hwloop_spec.md). So the taps go into
 * 2 dot4 (8 taps = 2 words), and the loop runs over the OUTPUTS.
 *
 * The alignment problem: output n needs samples x[n .. n+7] (after reversing
 * the taps), and n can be any number, but lw needs a multiple of 4. So we keep
 * 4 copies of the input, copy s shifted left by s bytes: then the 8 samples of
 * output n = 4q + s are words q and q+1 of copy s, both aligned. The same
 * trick is planned for the 3x3 convolution. Cost: 4 x 72 bytes of DMEM, and
 * the copying is INCLUDED in the timed part.
 *
 * Must print the same CHECK as fir.c / tools/fir_ref.py.
 * Simulation: sh tools/run_soc.sh fir_fast "FIR OK"
 */
#include <stdint.h>
#include "mmio.h"
#include "print.h"
#include "neurorv.h"

#define TAPS 8
#define N    64
#define XLEN (N + TAPS - 1)                     /* 71 samples incl. 7 zeros of history */

static const int8_t h[TAPS] = {3, -5, 12, 31, 31, 12, -5, 3};
static int8_t  x[XLEN];
static int8_t  xs[4][XLEN + 1] __attribute__((aligned(4)));   /* 4 shifted copies */
static int32_t y[N];
static uint32_t hw[2];                          /* reversed taps, packed 4 per word */

static uint32_t checksum(void)
{
    uint32_t check = 0;
    for (int n = 0; n < N; n++) check = (check << 1 | check >> 31) ^ (uint32_t)y[n];
    return check;
}

static void plain(void)                         /* exactly fir.c */
{
    for (int n = 0; n < N; n++) {
        int32_t acc = 0;
        for (int k = 0; k < TAPS; k++)
            acc += h[k] * x[n + TAPS - 1 - k];
        y[n] = acc;
    }
}

static void fast(void)
{
    /* y[n] = sum_j hr[j] * x[n + j], hr[j] = h[7 - j] (taps reversed) */
    for (int j = 0; j < 8; j++)
        ((int8_t *)hw)[j] = h[TAPS - 1 - j];
    for (int s = 0; s < 4; s++)                 /* copy s: xs[s][i] = x[i + s] */
        for (int i = 0; i < XLEN + 1; i++)
            xs[s][i] = (i + s < XLEN) ? x[i + s] : 0;

    uint32_t h0 = hw[0], h1 = hw[1];
    for (int s = 0; s < 4; s++) {
        const uint32_t *p = (const uint32_t *)xs[s];
        int32_t *py = &y[s];                    /* outputs s, s+4, s+8, ... */
        uint32_t a, b;
        int32_t acc;
        /* 16 outputs per copy, 8-instruction body, no branch */
        __asm__ volatile (
            "lui  t0, %%hi(1f)\n\t"
            "addi t0, t0, %%lo(1f)\n\t"
            ".insn r 0x2B, 0, 0, x0, %[n], t0\n\t"        /* lp.setup 16, end = 1f */
            "lw   %[a], 0(%[p])\n\t"
            "lw   %[b], 4(%[p])\n\t"
            "addi %[p], %[p], 4\n\t"
            "addi %[acc], x0, 0\n\t"
            ".insn r 0x0B, 0, 0, %[acc], %[a], %[h0]\n\t" /* dot4: taps 0..3 */
            ".insn r 0x0B, 0, 0, %[acc], %[b], %[h1]\n\t" /* dot4: taps 4..7 */
            "sw   %[acc], 0(%[py])\n\t"
            "1: addi %[py], %[py], 16\n\t"
            : [p] "+r"(p), [py] "+r"(py), [a] "=&r"(a), [b] "=&r"(b), [acc] "=&r"(acc)
            : [n] "r"(N / 4), [h0] "r"(h0), [h1] "r"(h1) : "t0", "memory");
    }
}

int main(void)
{
    for (int i = 0; i < TAPS - 1; i++) x[i] = 0;
    for (int n = 0; n < N; n++)
        x[n + TAPS - 1] = (int8_t)(((n & 8) ? 60 : -60) + (n & 7));

    uint32_t c0 = read_cycles();
    plain();
    uint32_t cp = read_cycles() - c0;
    uint32_t kp = checksum();
    for (int n = 0; n < N; n++) y[n] = 0;

    c0 = read_cycles();
    fast();
    uint32_t cf = read_cycles() - c0;
    uint32_t kf = checksum();

    uart_puts("plain     cycles="); putdec(cp); uart_puts(" CHECK="); puthex(kp); uart_puts("\r\n");
    uart_puts("dot4+loop cycles="); putdec(cf); uart_puts(" CHECK="); puthex(kf); uart_puts("\r\n");
    uart_puts("speedup="); putdec((cp + cf / 2) / cf); uart_puts("x\r\n");
    int ok = (kp == kf);
    uart_puts("fir CHECK="); puthex(kf); uart_puts("\r\n");
    uart_puts(ok ? "FIR OK\r\n" : "FIR FAILED\r\n");
    SEG_VALUE = ok ? cf : 0xBAD0BAD0u;
    return !ok;
}
