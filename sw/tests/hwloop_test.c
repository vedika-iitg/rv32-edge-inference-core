/*
 * hwloop_test.c - the hardware loop inside the core, tested from C
 * (week 3, Vedika tests Yukta's unit, as on the team slide).
 * tb/tb_hw_loop.v already tests the unit alone; this checks it in the real
 * pipeline, with real fetch timing:
 *
 *   1. N = 10, 3-instruction body (the minimum, docs/hwloop_spec.md)
 *   2. N = 1, and N = 0 (runs once, by the spec)
 *   3. N = 1000
 *   4. a taken branch INSIDE the body (it must win over the loop jump)
 *   5. a second loop right after the first (re-arm)
 *   6. the real use: lw, lw, dot4 body over 16 words
 *   7. timing: hardware loop vs the same body closed with bne
 *
 * The end address goes in with lui + addi (%hi/%lo), not `la`: `la` becomes
 * AUIPC, which the course core does not have.
 * Simulation: sh tools/run_soc.sh hwloop_test "HWLOOP OK"
 */
#include "mmio.h"
#include "print.h"
#include "neurorv.h"

static int failures;

static void check(const char *name, int32_t got, int32_t want)
{
    uart_puts(got == want ? "PASS " : "FAIL ");
    uart_puts(name); uart_puts(": got "); putdec(got);
    uart_puts(", want "); putdec(want); uart_puts("\r\n");
    if (got != want) failures++;
}

/* body: i++, s += i, k += 2  ->  s = 1+2+...+N, k = 2N (N = 0 behaves as 1) */
static int32_t loop3(int32_t n, int32_t *k_out)
{
    int32_t s = 0, i = 0, k = 0;
    __asm__ volatile (
        "lui  t0, %%hi(1f)\n\t"
        "addi t0, t0, %%lo(1f)\n\t"
        ".insn r 0x2B, 0, 0, x0, %[n], t0\n\t"     /* lp.setup n, end = 1f */
        "addi %[i], %[i], 1\n\t"
        "add  %[s], %[s], %[i]\n\t"
        "1: addi %[k], %[k], 2\n\t"                /* last body instruction */
        : [s] "+r"(s), [i] "+r"(i), [k] "+r"(k) : [n] "r"(n) : "t0");
    *k_out = k;
    return s;
}

int main(void)
{
    int32_t k, s, odd;
    uint32_t c0, c1;
    failures = 0;

    /* 1 - 3 */
    s = loop3(10, &k);   check("N=10 sum", s, 55);  check("N=10 count", k, 20);
    s = loop3(1, &k);    check("N=1 sum", s, 1);    check("N=1 count", k, 2);
    s = loop3(0, &k);    check("N=0 runs once", k, 2);
    s = loop3(1000, &k); check("N=1000 sum", s, 500500); check("N=1000 count", k, 2000);

    /* 4. branch inside the body: on odd i skip the add. Body is 4
       instructions, the beqz jumps to the LAST one (still inside the body). */
    s = 0; k = 0; odd = 0;
    {
        int32_t i = 0, t;
        __asm__ volatile (
            "lui  t0, %%hi(1f)\n\t"
            "addi t0, t0, %%lo(1f)\n\t"
            ".insn r 0x2B, 0, 0, x0, %[n], t0\n\t"
            "addi %[i], %[i], 1\n\t"
            "andi %[t], %[i], 1\n\t"
            "bnez %[t], 1f\n\t"                     /* odd: jump to the end instruction */
            "add  %[s], %[s], %[i]\n\t"             /* even i only */
            "1: addi %[k], %[k], 1\n\t"
            : [s] "+r"(s), [i] "+r"(i), [k] "+r"(k), [t] "=&r"(t) : [n] "r"(10) : "t0");
    }
    check("branch in body: sum of even i", s, 2 + 4 + 6 + 8 + 10);
    check("branch in body: iterations", k, 10);

    /* 5. two loops back to back: the second must re-arm */
    s = loop3(5, &k) + loop3(4, &odd);
    check("re-arm", s, 15 + 10);
    check("re-arm count", k + odd, 10 + 8);

    /* 6. the real inner loop: acc += dot4(x[i], w[i]) over 16 words */
    static const uint32_t x[16] = {
        0x04030201u, 0x01010101u, 0x7F7F7F7Fu, 0x80808080u, 0, 0, 0x00000001u, 0x10000000u,
        0x04030201u, 0x01010101u, 0x7F7F7F7Fu, 0x80808080u, 0, 0, 0x00000001u, 0x10000000u };
    static const uint32_t w[16] = {
        0x08070605u, 0xFFFFFFFFu, 0x7F7F7F7Fu, 0x80808080u, 0x12345678u, 0, 0x0000007Fu, 0x02000000u,
        0x08070605u, 0xFFFFFFFFu, 0x7F7F7F7Fu, 0x80808080u, 0x12345678u, 0, 0x0000007Fu, 0x02000000u };
    int32_t want = 0;
    for (int i = 0; i < 16; i++) want = dot4(want, x[i], w[i]);     /* plain C loop */
    {
        int32_t acc = 0;
        const uint32_t *px = x, *pw = w;
        uint32_t a, b;
        __asm__ volatile (
            "lui  t0, %%hi(1f)\n\t"
            "addi t0, t0, %%lo(1f)\n\t"
            ".insn r 0x2B, 0, 0, x0, %[n], t0\n\t"
            "lw   %[a], 0(%[px])\n\t"
            "lw   %[b], 0(%[pw])\n\t"
            "addi %[px], %[px], 4\n\t"
            "addi %[pw], %[pw], 4\n\t"
            "1: .insn r 0x0B, 0, 0, %[acc], %[a], %[b]\n\t"   /* dot4 is the last one */
            : [acc] "+r"(acc), [px] "+r"(px), [pw] "+r"(pw), [a] "=&r"(a), [b] "=&r"(b)
            : [n] "r"(16) : "t0");
        check("dot4 loop", acc, want);
    }

    /* 7. timing, 100 iterations of a 3-instruction body */
    {
        int32_t i = 0, n = 100, t = 0;
        __asm__ volatile (
            "lui  t0, %%hi(1f)\n\t"
            "addi t0, t0, %%lo(1f)\n\t"
            "rdcycle %[c0]\n\t"
            ".insn r 0x2B, 0, 0, x0, %[n], t0\n\t"
            "addi %[i], %[i], 1\n\t"
            "addi %[t], %[t], 1\n\t"
            "1: addi %[t], %[t], 1\n\t"
            "rdcycle %[c1]\n\t"
            : [c0] "=&r"(c0), [c1] "=&r"(c1), [i] "+r"(i), [t] "+r"(t) : [n] "r"(n) : "t0");
        /* lp.setup + 300 body instructions + the 2nd rdcycle: 302 cycles */
        check("hw loop: cycles for 100 x 3", c1 - c0, 302);
        putkv("hw loop cycles", c1 - c0);
    }
    {
        int32_t i = 0, n = 100, t = 0;
        __asm__ volatile (
            "rdcycle %[c0]\n\t"
            "2: addi %[t], %[t], 1\n\t"
            "addi %[t], %[t], 1\n\t"
            "addi %[i], %[i], 1\n\t"
            "bne  %[i], %[n], 2b\n\t"
            "rdcycle %[c1]\n\t"
            : [c0] "=&r"(c0), [c1] "=&r"(c1), [i] "+r"(i), [t] "+r"(t) : [n] "r"(n));
        /* 4 instructions x 100 + 2 flushed cycles x 99 taken bne + 1 = 599 */
        check("bne loop: cycles for 100 x (3 + bne)", c1 - c0, 599);
    }

    uart_puts(failures ? "HWLOOP FAILED\r\n" : "HWLOOP OK\r\n");
    SEG_VALUE = failures ? 0xBAD00000u + failures : 0x100F0000u;
    return failures;
}
