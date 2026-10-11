/*
 * insn_check.c - first instruction self-test for the NeuroRV extensions.
 *
 * Uses every macro in neurorv.h once, checks the answer against the value
 * from the Python golden models, and prints PASS/FAIL per instruction on
 * the UART. main() returns the number of failures in a0, so a simulation
 * testbench can check a0 == 0 without a UART.
 *
 *   make insn_check
 *   python3 ../tools/rv32_iss.py build/insn_check/imem.hex build/insn_check/dmem.hex
 */
#include "neurorv.h"
#include "mmio.h"

static int failures;

static void check(const char *name, int32_t got, int32_t want)
{
    uart_puts(got == want ? "PASS " : "FAIL ");
    uart_puts(name);
    uart_puts("\r\n");
    if (got != want)
        failures++;
}

/* 1 + 2 + ... + n using the hardware loop. The body is three instructions;
 * label 1 marks the last one, whose address goes in rs2 of lp.setup. */
static int32_t loop_sum(int32_t n, int32_t *twice)
{
    int32_t s = 0, i = 0, k = 0;
    __asm__ volatile (
        "lui   t0, %%hi(1f)\n\t"
        "addi  t0, t0, %%lo(1f)\n\t"
        ".insn r 0x2B, 0, 0, x0, %[n], t0\n\t"   /* lp.setup n, end=1f */
        "addi  %[i], %[i], 1\n\t"
        "add   %[s], %[s], %[i]\n\t"
        "1: addi %[k], %[k], 2\n\t"
        : [s] "+r"(s), [i] "+r"(i), [k] "+r"(k)
        : [n] "r"(n)
        : "t0");
    *twice = k;
    return s;
}

int main(void)
{
    /* values from model/dot4_ref.py edge case 7 and 1, m5_golden.py */
    check("dot4 lanes", dot4(0, 0x04030201u, 0x08070605u), 70);
    check("dot4 -128", dot4(0, 0x80808080u, 0x80808080u), 65536);
    check("dot4 wrap", dot4(0x7FFFFFFF, 0x01010101u, 0x01010101u), (int32_t)0x80000003);
    check("rqrelu", rqrelu(100000, 9252), 55);
    check("rqrelu neg", rqrelu(-1000, 9252), 0);
    check("rqrelu sat", rqrelu(0x7FFFFFFF, 9252), 127);
    check("relu", relu(-5), 0);

    uint32_t s = ARGMAX_INIT;
    s = argmax_step(s, 7, 0);
    s = argmax_step(s, 9, 1);
    s = argmax_step(s, 9, 2);              /* tie: first index (1) wins */
    s = argmax_step(s, -3, 3);
    check("argmax", ARGMAX_INDEX(s), 1);

    int32_t k;
    check("hwloop sum", loop_sum(10, &k), 55);
    check("hwloop count", k, 20);

    uint32_t c0 = read_cycles();
    uint32_t c1 = read_cycles();
    check("rdcycle moves", c1 > c0, 1);

    uart_puts(failures ? "SELFTEST FAILED\r\n" : "SELFTEST OK\r\n");
    return failures;
}
