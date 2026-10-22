/*
 * counters_test.c - checks the cycle and instret counters inside the core
 * (week 3, Hasini). Every expected number below is worked out from the
 * pipeline, so this also tests what we say in the viva about it:
 *
 *   1. straight-line code (2 reads + 8 addi): one instruction per cycle,
 *      so the cycle and instret differences are equal
 *   2. a load followed at once by an instruction that uses it: still no
 *      extra cycle (the WB bypass forwards the load data, docs/third_read_port.md)
 *   3. one taken jump: 2 instructions but 4 cycles (the 2 squashed slots)
 *   4. a taken branch that is NOT taken: no penalty
 *
 * Prints one PASS/FAIL line per check, then COUNTERS OK / COUNTERS FAILED.
 * Simulation: sh tools/run_soc.sh counters_test "COUNTERS OK"
 */
#include "mmio.h"
#include "print.h"
#include "neurorv.h"

static int failures;

static void check(const char *name, uint32_t got, uint32_t want)
{
    uart_puts(got == want ? "PASS " : "FAIL ");
    uart_puts(name); uart_puts(": got "); putdec(got);
    uart_puts(", want "); putdec(want); uart_puts("\r\n");
    if (got != want) failures++;
}

static volatile uint32_t word = 5;

int main(void)
{
    uint32_t c0, c1, i0, i1, t;
    failures = 0;
    word = 5;            /* again here: CPU RESET does not reload the "= 5" from the bitstream */

    /* 1. straight-line code. One asm block, so gcc cannot move anything in. */
    __asm__ volatile (
        "rdcycle   %0\n\t"  "rdinstret %2\n\t"
        "addi t0, x0, 1\n\t" "addi t1, x0, 2\n\t" "addi t2, x0, 3\n\t" "addi t3, x0, 4\n\t"
        "addi t4, x0, 5\n\t" "addi t5, x0, 6\n\t" "addi t6, x0, 7\n\t" "addi a5, x0, 8\n\t"
        "rdcycle   %1\n\t"  "rdinstret %3\n\t"
        : "=&r"(c0), "=&r"(c1), "=&r"(i0), "=&r"(i1)
        :: "t0", "t1", "t2", "t3", "t4", "t5", "t6", "a5");
    /* rdcycle(c0), rdinstret, 8 addi, then rdcycle(c1): 10 cycles apart.
       rdinstret(i0) ... rdinstret(i1): i0's own read, 8 addi, rdcycle = 10. */
    check("straight-line cycles", c1 - c0, 10);
    check("straight-line instret", i1 - i0, 10);

    /* 2. load-use back to back */
    __asm__ volatile (
        "rdcycle %0\n\t"
        "lw   t0, 0(%2)\n\t"
        "addi t0, t0, 1\n\t"          /* uses the load result in the very next cycle */
        "rdcycle %1\n\t"
        : "=&r"(c0), "=&r"(c1) : "r"(&word) : "t0");
    check("load-use cycles", c1 - c0, 3);

    /* 3. one taken jump: rdcycle, j, (2 squashed), rdcycle */
    __asm__ volatile (
        "rdcycle   %0\n\t"  "rdinstret %2\n\t"
        "j 1f\n\t"
        "addi x0, x0, 0\n\t"          /* skipped: fetched, then squashed */
        "addi x0, x0, 0\n\t"
        "1: rdcycle %1\n\t" "rdinstret %3\n\t"
        : "=&r"(c0), "=&r"(c1), "=&r"(i0), "=&r"(i1));
    /* cycles: rdinstret, j, 2 squashed slots, then rdcycle = 5 apart; squashed
       instructions do not retire: rdinstret, j, rdcycle = 3 */
    check("taken jump cycles", c1 - c0, 5);
    check("taken jump instret", i1 - i0, 3);

    /* 4. a branch that falls through costs nothing */
    __asm__ volatile (
        "rdcycle %0\n\t"
        "bne x0, x0, 1f\n\t"
        "addi %2, x0, 1\n\t"
        "1: rdcycle %1\n\t"
        : "=&r"(c0), "=&r"(c1), "=&r"(t));
    check("not-taken branch cycles", c1 - c0, 3);

    /* the counters keep moving and never go backwards */
    c0 = read_cycles(); c1 = read_cycles();
    check("rdcycle moves", c1 > c0, 1);

    uart_puts(failures ? "COUNTERS FAILED\r\n" : "COUNTERS OK\r\n");
    SEG_VALUE = failures ? 0xBAD0000u + failures : 0xC0C0C0C0u;
    return failures;
}
