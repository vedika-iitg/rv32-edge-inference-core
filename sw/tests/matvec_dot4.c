/*
 * matvec_dot4.c - the same 16 x 64 int8 matrix-vector product as matvec.c,
 * three ways, each timed with rdcycle (week 3, Vedika). This is the first
 * plain-vs-DOT4 measurement on our own core (milestone M5; M7 repeats it on
 * the board with MNIST):
 *
 *   plain       acc += W[r][c] * x[c]       1,024 software multiplies (__mulsi3)
 *   dot4        acc = dot4(acc, x4, w4)     256 dot4, loop closed by bne
 *   dot4+loop   same, inner loop on lp.setup (Yukta's hardware loop)
 *
 * All three must give CHECK = the value tools/matvec_ref.py prints, the same
 * as plain matvec.c. Cycle counts depend only on the program, not the clock;
 * time = cycles / 50 MHz on the board.
 *
 * Simulation: sh tools/run_soc.sh matvec_dot4 "MATVEC OK"
 */
#include <stdint.h>
#include "mmio.h"
#include "print.h"
#include "neurorv.h"

#define ROWS 16
#define COLS 64
#define WORDS (COLS / 4)

/* aligned(4): dot4 reads 4 bytes with one lw, so rows must start on a word */
static int8_t  W[ROWS][COLS] __attribute__((aligned(4)));
static int8_t  x[COLS]       __attribute__((aligned(4)));
static int32_t y[ROWS];

static uint32_t seed;
static int8_t rnd8(void)                       /* same generator as matvec.c */
{
    seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5;
    return (int8_t)seed;
}

static uint32_t checksum(void)
{
    uint32_t check = 0;
    for (int r = 0; r < ROWS; r++) check = (check << 1 | check >> 31) ^ (uint32_t)y[r];
    return check;
}

static void plain(void)
{
    for (int r = 0; r < ROWS; r++) {
        int32_t acc = 0;
        for (int c = 0; c < COLS; c++)
            acc += W[r][c] * x[c];
        y[r] = acc;
    }
}

static void with_dot4(void)
{
    const uint32_t *x4 = (const uint32_t *)x;
    for (int r = 0; r < ROWS; r++) {
        const uint32_t *w4 = (const uint32_t *)W[r];
        int32_t acc = 0;
        for (int i = 0; i < WORDS; i++)
            acc = dot4(acc, x4[i], w4[i]);     /* 4 multiply-adds, 1 cycle */
        y[r] = acc;
    }
}

static void with_dot4_loop(void)
{
    for (int r = 0; r < ROWS; r++) {
        const uint32_t *px = (const uint32_t *)x, *pw = (const uint32_t *)W[r];
        int32_t acc = 0;
        uint32_t a, b;
        /* body = 5 instructions, run WORDS times, no branch */
        __asm__ volatile (
            "lui  t0, %%hi(1f)\n\t"
            "addi t0, t0, %%lo(1f)\n\t"
            ".insn r 0x2B, 0, 0, x0, %[n], t0\n\t"      /* lp.setup WORDS, end = 1f */
            "lw   %[a], 0(%[px])\n\t"
            "lw   %[b], 0(%[pw])\n\t"
            "addi %[px], %[px], 4\n\t"
            "addi %[pw], %[pw], 4\n\t"
            "1: .insn r 0x0B, 0, 0, %[acc], %[a], %[b]\n\t"   /* dot4 */
            : [acc] "+r"(acc), [px] "+r"(px), [pw] "+r"(pw), [a] "=&r"(a), [b] "=&r"(b)
            : [n] "r"(WORDS) : "t0", "memory");
        y[r] = acc;
    }
}

static uint32_t run(const char *name, void (*f)(void), uint32_t *check)
{
    for (int r = 0; r < ROWS; r++) y[r] = 0;
    uint32_t c0 = read_cycles();
    f();
    uint32_t c = read_cycles() - c0;
    *check = checksum();
    uart_puts(name); uart_puts(" cycles="); putdec(c);
    uart_puts(" CHECK="); puthex(*check); uart_puts("\r\n");
    return c;
}

static void put_ratio(uint32_t a, uint32_t b)  /* a / b with one decimal */
{
    uint32_t t = (a * 10u + b / 2) / b;
    putdec(t / 10); uart_putc('.'); putdec(t % 10); uart_putc('x');
}

int main(void)
{
    seed = 2202u;                              /* in main, not "= 2202" above: CPU RESET keeps DMEM */
    for (int r = 0; r < ROWS; r++)
        for (int c = 0; c < COLS; c++) W[r][c] = rnd8();
    for (int c = 0; c < COLS; c++) x[c] = rnd8();

    uint32_t k0, k1, k2;
    uint32_t p  = run("plain    ", plain, &k0);
    uint32_t d  = run("dot4     ", with_dot4, &k1);
    uint32_t dl = run("dot4+loop", with_dot4_loop, &k2);

    uart_puts("speedup dot4 "); put_ratio(p, d);
    uart_puts(", dot4+loop "); put_ratio(p, dl); uart_puts("\r\n");

    int ok = (k0 == k1) && (k1 == k2);
    uart_puts(ok ? "matvec CHECK=" : "MISMATCH CHECK="); puthex(k0); uart_puts("\r\n");
    uart_puts(ok ? "MATVEC OK\r\n" : "MATVEC FAILED\r\n");
    SEG_VALUE = ok ? d : 0xBAD0BAD0u;          /* 7-seg: dot4 cycles, in hex */
    return !ok;
}
