/*
 * dot4_test.c - DOT4 inside the core, tested from C (week 3, Hasini tests
 * Vedika's unit, as on the team slide). What it checks:
 *
 *   1. the 10 edge cases of model/dot4_ref.py (same numbers as tb/tb_dot4.v)
 *   2. 200 random words: hardware dot4 == the same sum done in plain C
 *   3. hazards the unit testbench cannot see, because they need the pipeline:
 *      - 4 dot4 back to back into the same rd (old rd comes from the WB bypass
 *        of the THIRD read port, docs/third_read_port.md)
 *      - a load straight into the accumulator, then dot4 on it next cycle
 *      - a dot4 in the shadow of a taken jump must change nothing
 *   4. the DOT4 counter (csr 0xC03) counts exactly the dot4s that retire, and
 *      8 back-to-back dot4 take 8 cycles (no stall)
 *
 * Simulation: sh tools/run_soc.sh dot4_test "DOT4 OK"
 */
#include "mmio.h"
#include "print.h"
#include "neurorv.h"

static int failures;

static void check(const char *name, int32_t got, int32_t want)
{
    if (got != want) {
        uart_puts("FAIL "); uart_puts(name); uart_puts(": got "); puthex(got);
        uart_puts(", want "); puthex(want); uart_puts("\r\n");
        failures++;
    }
}

/* plain C reference: 4 software multiplies (libgcc __mulsi3) */
static int32_t sw_dot4(int32_t acc, uint32_t a, uint32_t b)
{
    for (int i = 0; i < 4; i++)
        acc += (int32_t)(int8_t)(a >> (8 * i)) * (int32_t)(int8_t)(b >> (8 * i));
    return acc;
}

static const struct { int32_t acc; uint32_t a, b; int32_t want; } edge[10] = {
    { 0, 0x80808080u, 0x80808080u, 65536 },          /* (-128)*(-128) x 4 */
    { 0, 0x80808080u, 0x7F7F7F7Fu, -65024 },         /* (-128)*127 x 4 */
    { 0, 0x7F7F7F7Fu, 0x7F7F7F7Fu, 64516 },          /* 127*127 x 4 */
    { 0, 0x00000000u, 0x00000000u, 0 },              /* zeros */
    { 0, 0x1E000000u, 0x28000000u, 1200 },           /* only lane 3 */
    { 0, 0xF60AF60Au, 0x0A0A0A0Au, 0 },              /* signs cancel */
    { 0, 0x04030201u, 0x08070605u, 70 },             /* [1,2,3,4].[5,6,7,8] */
    { 2147483647, 0x01010101u, 0x01010101u, -2147483645 },  /* wraps mod 2^32 */
    { -100, 0x0A0A0A0Au, 0x05050505u, 100 },         /* negative accumulator */
    { 100, 0x0806FC02u, 0x09F90503u, 116 },          /* mixed */
};

static uint32_t seed;
static uint32_t rnd(void) { seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5; return seed; }

static volatile int32_t mem_acc;

int main(void)
{
    failures = 0;
    seed = 12345u;                    /* set in main, never "= 12345" above: CPU RESET keeps DMEM */
    uint32_t n0 = read_dot4_count();

    /* 1. edge cases: 10 dot4 */
    for (int i = 0; i < 10; i++)
        check("edge case", dot4(edge[i].acc, edge[i].a, edge[i].b), edge[i].want);
    uart_puts("edge cases done\r\n");

    /* 2. random: 200 dot4 */
    for (int i = 0; i < 200; i++) {
        uint32_t a = rnd(), b = rnd();
        int32_t acc = (int32_t)rnd();
        check("random", dot4(acc, a, b), sw_dot4(acc, a, b));
    }
    uart_puts("random done\r\n");

    /* 3a. 4 back-to-back dot4 into the same rd: 4 more dot4 */
    int32_t acc = 0;
    __asm__ volatile (
        ".insn r 0x0B, 0, 0, %0, %1, %2\n\t"
        ".insn r 0x0B, 0, 0, %0, %1, %2\n\t"
        ".insn r 0x0B, 0, 0, %0, %1, %2\n\t"
        ".insn r 0x0B, 0, 0, %0, %1, %2\n\t"
        : "+r"(acc) : "r"(0x04030201u), "r"(0x08070605u));
    check("back-to-back chain", acc, 4 * 70);

    /* 3b. load into the accumulator, use it in the next cycle: 1 more dot4 */
    mem_acc = 1000;
    __asm__ volatile (
        "lw %0, 0(%1)\n\t"
        ".insn r 0x0B, 0, 0, %0, %2, %3\n\t"
        : "=&r"(acc) : "r"(&mem_acc), "r"(0x04030201u), "r"(0x08070605u));
    check("load then dot4", acc, 1000 + 70);

    /* 3c. dot4 in a taken-jump shadow: squashed, rd keeps 5, not counted */
    acc = 5;
    __asm__ volatile (
        "j 1f\n\t"
        ".insn r 0x0B, 0, 0, %0, %1, %2\n\t"
        "1:\n\t"
        : "+r"(acc) : "r"(0x04030201u), "r"(0x08070605u));
    check("squashed dot4", acc, 5);

    /* 4. 8 dot4 back to back take 8 cycles: 8 more dot4 */
    uint32_t c0, c1;
    acc = 0;
    __asm__ volatile (
        "rdcycle %1\n\t"
        ".insn r 0x0B, 0, 0, %0, %3, %4\n\t" ".insn r 0x0B, 0, 0, %0, %3, %4\n\t"
        ".insn r 0x0B, 0, 0, %0, %3, %4\n\t" ".insn r 0x0B, 0, 0, %0, %3, %4\n\t"
        ".insn r 0x0B, 0, 0, %0, %3, %4\n\t" ".insn r 0x0B, 0, 0, %0, %3, %4\n\t"
        ".insn r 0x0B, 0, 0, %0, %3, %4\n\t" ".insn r 0x0B, 0, 0, %0, %3, %4\n\t"
        "rdcycle %2\n\t"
        : "+r"(acc), "=&r"(c0), "=&r"(c1) : "r"(0x01010101u), "r"(0x01010101u));
    check("8 dot4 result", acc, 32);
    check("8 dot4 cycles", c1 - c0, 9);       /* 8 dot4 + the 2nd rdcycle itself */

    uint32_t n = read_dot4_count() - n0;
    check("dot4 counter", n, 10 + 200 + 4 + 1 + 8);
    putkv("dot4 retired", n);

    uart_puts(failures ? "DOT4 FAILED\r\n" : "DOT4 OK\r\n");
    SEG_VALUE = failures ? 0xBAD00000u + failures : 0xD0740000u + n;
    return failures;
}
