/*
 * nn_ops_test.c - verification of the custom neural-network instructions:
 * rqrelu, relu, and argmax.
 *
 * Checks:
 *   1. Golden boundary cases from docs/isa.md and m5_golden.py:
 *      - rqrelu: negatives, shift boundaries (0->1, 127->128 clamp), saturation, rs2 high bits
 *      - relu: negative numbers clamp to 0, zero and positives pass through, max int32
 *      - argmax: -32768 init, strict > tie-breaking (first index wins), all-negative scores
 *   2. 2-cycle timing of rqrelu (via ex_busy hold):
 *      - rqrelu takes 2 EX cycles (c1 - c0 = 4 vs 3 for relu/1-cycle ops)
 *      - back-to-back 4x rqrelu takes 8 EX cycles (10 cycles total)
 *   3. Pipeline hazards and forwarding:
 *      - RAW on rs1 / rs2 immediately following rqrelu
 *      - back-to-back rqrelu dependency
 *      - RAW on third read port (rd forwarding) during chained argmax
 *      - full dot4 -> rqrelu -> relu -> argmax dataflow
 *      - squashed rqrelu in taken jump shadow (must not stall or modify rd)
 *   4. Random stress vectors against plain C software reference.
 *
 * Week 3 (Vidhathri).
 * Simulation:
 *   sh tools/run_soc.sh nn_ops_test "NN_OPS OK"
 */
#include "mmio.h"
#include "print.h"
#include "neurorv.h"

static int failures;

static void check(const char *name, uint32_t got, uint32_t want)
{
    if (got != want) {
        uart_puts("FAIL ");
        uart_puts(name);
        uart_puts(": got ");
        putdec(got);
        uart_puts(", want ");
        putdec(want);
        uart_puts("\r\n");
        failures++;
    } else {
        uart_puts("PASS ");
        uart_puts(name);
        uart_puts("\r\n");
    }
}

static void check_hex(const char *name, uint32_t got, uint32_t want)
{
    if (got != want) {
        uart_puts("FAIL ");
        uart_puts(name);
        uart_puts(": got 0x");
        puthex(got);
        uart_puts(", want 0x");
        puthex(want);
        uart_puts("\r\n");
        failures++;
    } else {
        uart_puts("PASS ");
        uart_puts(name);
        uart_puts("\r\n");
    }
}

static int32_t sw_rqrelu(int32_t sum, int32_t mult)
{
    int64_t prod = (int64_t)sum * (int64_t)(int16_t)(mult & 0xFFFF);
    int32_t shifted = (int32_t)(prod >> 24);
    if (shifted < 0) return 0;
    if (shifted > 127) return 127;
    return shifted;
}

static uint32_t seed;
static uint32_t rnd(void)
{
    seed ^= seed << 13;
    seed ^= seed >> 17;
    seed ^= seed << 5;
    return seed;
}

int main(void)
{
    failures = 0;
    seed = 42202u;
    uart_puts("nn_ops_test starting\r\n");

    /* =====================================================================
     * 1. Golden boundary checks (docs/isa.md, m5_golden.py, tb_requant_relu)
     * ===================================================================== */
    /* rqrelu: negative accumulators must clamp to 0 */
    check("rqrelu: zero", rqrelu(0, 9252), 0);
    check("rqrelu: neg -1", rqrelu(-1, 9252), 0);
    check("rqrelu: neg -1000", rqrelu(-1000, 9252), 0);
    check("rqrelu: neg min_int", rqrelu((int32_t)0x80000000, 9252), 0);

    /* rqrelu: exact 0 -> 1 boundary ((acc * 9252) >> 24) */
    check("rqrelu: bound shift 0", rqrelu(1813, 9252), 0);
    check("rqrelu: bound shift 1", rqrelu(1814, 9252), 1);

    /* rqrelu: typical value */
    check("rqrelu: 100k", rqrelu(100000, 9252), 55);

    /* rqrelu: exact 127 -> 128 clamp boundary */
    check("rqrelu: bound shift 127", rqrelu(232110, 9252), 127);
    check("rqrelu: bound shift 128", rqrelu(232111, 9252), 127);
    check("rqrelu: max pos sat", rqrelu(0x7FFFFFFF, 9252), 127);

    /* rqrelu: rs2 bits 31:16 must be ignored */
    check("rqrelu: rs2 high bits", rqrelu(100000, 0xABCD0000 | 9252), 55);

    /* relu: negative numbers clamp to 0, zero and positives pass through */
    check("relu: neg -5", relu(-5), 0);
    check("relu: neg -1", relu(-1), 0);
    check("relu: neg min_int", relu((int32_t)0x80000000), 0);
    check("relu: zero", relu(0), 0);
    check("relu: pos 1", relu(1), 1);
    check("relu: pos 100", relu(100), 100);
    check_hex("relu: max pos", relu(0x7FFFFFFF), 0x7FFFFFFF);

    /* argmax: initial value, strict >, ties, negative scores */
    uint32_t s = ARGMAX_INIT;
    /* -32768 on init tie: strict > keeps index 0 */
    s = argmax_step(s, -32768, 1);
    check("argmax: init tie", ARGMAX_INDEX(s), 0);

    /* Update with positive and ties */
    s = argmax_step(s, 7, 0);
    s = argmax_step(s, 9, 1);
    s = argmax_step(s, 9, 2);      /* tie: first index 1 must win */
    s = argmax_step(s, -3, 3);
    check("argmax: tie first wins", ARGMAX_INDEX(s), 1);

    /* Argmax with all negative scores */
    uint32_t s_neg = ARGMAX_INIT;
    s_neg = argmax_step(s_neg, -100, 0);
    s_neg = argmax_step(s_neg, -20, 1);
    s_neg = argmax_step(s_neg, -50, 2);
    check("argmax: all neg max", ARGMAX_INDEX(s_neg), 1);

    /* Full 10-class argmax (like MNIST) */
    static const int32_t scores[10] = { 10, -5, 20, 95, 40, -100, 30, 0, 95, 12 };
    uint32_t s_mnist = ARGMAX_INIT;
    for (uint32_t idx = 0; idx < 10; idx++) {
        s_mnist = argmax_step(s_mnist, scores[idx], idx);
    }
    check("argmax: 10-class tie", ARGMAX_INDEX(s_mnist), 3);

    /* =====================================================================
     * 2. Timing: rqrelu takes 2 EX cycles; relu and argmax take 1 EX cycle
     * ===================================================================== */
    uint32_t c0, c1, i0, i1;
    volatile int32_t acc = 100000, mult = 9252;
    int32_t res;

    /* 1x rqrelu timing: rdinstret, rqrelu (2 cycles), rdcycle = 4 cycles */
    __asm__ volatile (
        "rdcycle   %0\n\t"
        "rdinstret %2\n\t"
        ".insn r 0x0B, 1, 0, %4, %5, %6\n\t"
        "rdcycle   %1\n\t"
        "rdinstret %3\n\t"
        : "=&r"(c0), "=&r"(c1), "=&r"(i0), "=&r"(i1), "=r"(res)
        : "r"(acc), "r"(mult));
    check("rqrelu 1x cycles", c1 - c0, 4);
    check("rqrelu 1x instret", i1 - i0, 3);

    /* 1x relu timing: rdinstret, relu (1 cycle), rdcycle = 3 cycles */
    __asm__ volatile (
        "rdcycle   %0\n\t"
        "rdinstret %2\n\t"
        ".insn r 0x0B, 2, 0, %4, %5, x0\n\t"
        "rdcycle   %1\n\t"
        "rdinstret %3\n\t"
        : "=&r"(c0), "=&r"(c1), "=&r"(i0), "=&r"(i1), "=r"(res)
        : "r"(acc));
    check("relu 1x cycles", c1 - c0, 3);
    check("relu 1x instret", i1 - i0, 3);

    /* 4x back-to-back rqrelu: 1 rdinstret + 4 * 2 EX cycles + 1 rdcycle = 10 cycles */
    int32_t rA, rB, rC, rD;
    __asm__ volatile (
        "rdcycle   %0\n\t"
        "rdinstret %2\n\t"
        ".insn r 0x0B, 1, 0, %4, %8, %9\n\t"
        ".insn r 0x0B, 1, 0, %5, %8, %9\n\t"
        ".insn r 0x0B, 1, 0, %6, %8, %9\n\t"
        ".insn r 0x0B, 1, 0, %7, %8, %9\n\t"
        "rdcycle   %1\n\t"
        "rdinstret %3\n\t"
        : "=&r"(c0), "=&r"(c1), "=&r"(i0), "=&r"(i1),
          "=r"(rA), "=r"(rB), "=r"(rC), "=r"(rD)
        : "r"(acc), "r"(mult));
    check("rqrelu 4x cycles", c1 - c0, 10);
    check("rqrelu 4x instret", i1 - i0, 6);

    /* =====================================================================
     * 3. Pipeline hazards and forwarding (WB bypass & third read port)
     * ===================================================================== */
    /* Hazard A: RAW on rs1 immediately following rqrelu */
    int32_t h1_a, h1_b;
    __asm__ volatile (
        ".insn r 0x0B, 1, 0, %0, %2, %3\n\t"
        "addi   %1, %0, 10\n\t"
        : "=&r"(h1_a), "=&r"(h1_b)
        : "r"(100000), "r"(9252));
    check("hazard: rqrelu->rs1", h1_a, 55);
    check("hazard: rqrelu->rs1 addi", h1_b, 65);

    /* Hazard B: RAW on rs2 immediately following rqrelu */
    int32_t h2_a, h2_b;
    __asm__ volatile (
        ".insn r 0x0B, 1, 0, %0, %2, %3\n\t"
        "sub    %1, %4, %0\n\t"
        : "=&r"(h2_a), "=&r"(h2_b)
        : "r"(100000), "r"(9252), "r"(100));
    check("hazard: rqrelu->rs2 sub", h2_b, 45);

    /* Hazard C: Back-to-back rqrelu dependency (rs1 uses previous rqrelu output) */
    int32_t h3_a, h3_b;
    __asm__ volatile (
        ".insn r 0x0B, 1, 0, %0, %2, %3\n\t"
        ".insn r 0x0B, 1, 0, %1, %0, %3\n\t"
        : "=&r"(h3_a), "=&r"(h3_b)
        : "r"(100000), "r"(9252));
    check("hazard: chained rqrelu r1", h3_a, 55);
    check("hazard: chained rqrelu r2", h3_b, 0);

    /* Hazard D: Third read port bypass on chained argmax */
    uint32_t h_am = ARGMAX_INIT;
    __asm__ volatile (
        ".insn r 0x0B, 3, 0, %0, %1, %2\n\t"
        ".insn r 0x0B, 3, 0, %0, %3, %4\n\t"
        ".insn r 0x0B, 3, 0, %0, %5, %6\n\t"
        : "+r"(h_am)
        : "r"(10), "r"(0),
          "r"(50), "r"(1),
          "r"(30), "r"(2));
    check("hazard: chained argmax index", ARGMAX_INDEX(h_am), 1);
    check("hazard: chained argmax value", (int32_t)(h_am >> 16), 50);

    /* Hazard E: Full dot4 -> rqrelu -> relu -> argmax chain */
    int32_t acc_dot = 100;
    int32_t relu_out;
    uint32_t s_chain = ARGMAX_INIT;
    __asm__ volatile (
        /* dot4: acc_dot = 100 + 4 * (20 * 20) = 1700 */
        ".insn r 0x0B, 0, 0, %[acc], %[w], %[x]\n\t"
        /* rqrelu: (1700 * 9252) >> 24 = 0 */
        ".insn r 0x0B, 1, 0, %[r], %[acc], %[m]\n\t"
        /* relu: max(0, 0) = 0 */
        ".insn r 0x0B, 2, 0, %[r], %[r], x0\n\t"
        /* argmax: step with score = relu_out, index = 7 */
        ".insn r 0x0B, 3, 0, %[s], %[r], %[idx]\n\t"
        : [acc] "+r"(acc_dot), [r] "=&r"(relu_out), [s] "+r"(s_chain)
        : [w] "r"(0x14141414), [x] "r"(0x14141414), [m] "r"(9252), [idx] "r"(7));
    check("chain: dot4", acc_dot, 1700);
    check("chain: relu", relu_out, 0);
    check("chain: argmax", ARGMAX_INDEX(s_chain), 7);

    /* Hazard F: Squashed rqrelu in taken jump shadow (must not stall or modify rd) */
    int32_t squashed_rd = 42;
    __asm__ volatile (
        "j 1f\n\t"
        ".insn r 0x0B, 1, 0, %0, %1, %2\n\t"
        "1:\n\t"
        : "+r"(squashed_rd)
        : "r"(100000), "r"(9252));
    check("hazard: squashed rqrelu", squashed_rd, 42);

    /* =====================================================================
     * 4. Random stress vectors against C software reference
     * ===================================================================== */
    for (int k = 0; k < 100; k++) {
        int32_t rand_acc = (int32_t)rnd();
        int32_t rand_m = (rnd() & 1) ? 9252 : (int32_t)(int16_t)rnd();
        int32_t got = rqrelu(rand_acc, rand_m);
        int32_t want = sw_rqrelu(rand_acc, rand_m);
        if (got != want) {
            check("random rqrelu mismatch", got, want);
            break;
        }
    }
    uart_puts("PASS random rqrelu 100 cases\r\n");

    /* =====================================================================
     * Summary & 7-seg status
     * ===================================================================== */
    uart_puts(failures ? "NN_OPS FAILED\r\n" : "NN_OPS OK\r\n");
    SEG_VALUE = failures ? 0xBAD00000u + failures : 0x00090000u;
    return failures;
}
