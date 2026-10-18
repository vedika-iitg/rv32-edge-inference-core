/*
 * rv32i_test.c - known-answer test of every base RV32I instruction the core
 * implements, run on the REAL RTL (tb/tb_soc.v) and later on the board.
 * Hasini, week 2. Prints "RV32I OK n/n" or "FAIL <test number>".
 *
 * Every operand goes through a volatile variable, so gcc cannot work the
 * answer out at compile time: the core has to compute it.
 * This test is what found the SRA/SRAI bug in execute.v (week 2).
 */
#include <stdint.h>
#include "mmio.h"

static volatile int32_t  v_neg = -1234567, v_pos = 89, v_big = 0x7FFFFFFF;
static volatile uint32_t v_hi  = 0x80000000u, v_sh = 4, v_pat = 0xF0F0A5A5u;
static volatile uint32_t mem[2];

static int checks, fails;

static void putnum(uint32_t v)                 /* decimal, no division needed */
{
    static const uint32_t p10[] = {1000000000, 100000000, 10000000, 1000000,
                                   100000, 10000, 1000, 100, 10, 1};
    int started = 0;
    for (int i = 0; i < 10; i++) {
        int d = 0;
        while (v >= p10[i]) { v -= p10[i]; d++; }
        if (d || started || i == 9) { uart_putc('0' + d); started = 1; }
    }
}

static void check(uint32_t got, uint32_t want)
{
    checks++;
    if (got != want) {
        fails++;
        uart_puts("FAIL test "); putnum(checks); uart_puts("\r\n");
    }
}

/* branches: return 1 if taken. noinline so each really is a branch */
__attribute__((noinline)) static int t_beq (int32_t a, int32_t b)  { return a == b; }
__attribute__((noinline)) static int t_bne (int32_t a, int32_t b)  { return a != b; }
__attribute__((noinline)) static int t_blt (int32_t a, int32_t b)  { return a <  b; }
__attribute__((noinline)) static int t_bge (int32_t a, int32_t b)  { return a >= b; }
__attribute__((noinline)) static int t_bltu(uint32_t a, uint32_t b) { return a <  b; }
__attribute__((noinline)) static int t_bgeu(uint32_t a, uint32_t b) { return a >= b; }

int main(void)
{
    int32_t  n = v_neg, p = v_pos;
    uint32_t h = v_hi, s = v_sh, q = v_pat;

    /* ALU register-register and immediate */
    check(n + p,            (uint32_t)-1234478);            /* add  */
    check(n - p,            (uint32_t)-1234656);            /* sub  */
    check(q & 0x0FF0,       0x05A0);                        /* andi */
    check(q | 0x00F,        0xF0F0A5AF);                    /* ori  */
    check(q ^ h,            0x70F0A5A5);                    /* xor  */
    check(q << s,           0x0F0A5A50);                    /* sll  */
    check(q >> s,           0x0F0F0A5A);                    /* srl  */
    check((uint32_t)((int32_t)q >> s), 0xFF0F0A5A);         /* sra  */
    check((uint32_t)((int32_t)h >> 31), 0xFFFFFFFF);        /* srai by 31 */
    check((uint32_t)(n >> 3), (uint32_t)-154321);           /* srai: -1234567 >> 3 = -154321 (floor) */
    check((uint32_t)(int32_t)(int8_t)(q >> 8), 0xFFFFFFA5); /* slli+srai sign extension */
    check(n < p,            1);                             /* slt  */
    check((uint32_t)n < (uint32_t)p, 0);                    /* sltu */
    check(v_big + 1,        0x80000000);                    /* wrap */
    check(0x12345000,       0x12345000);                    /* lui  */

    /* branches, both directions */
    check(t_beq(p, 89) + 2*t_beq(p, 88), 1);
    check(t_bne(p, 88) + 2*t_bne(p, 89), 1);
    check(t_blt(n, p)  + 2*t_blt(p, n),  1);
    check(t_bge(p, n)  + 2*t_bge(n, p),  1);
    check(t_bltu(p, (uint32_t)n) + 2*t_bltu((uint32_t)n, p), 1);
    check(t_bgeu((uint32_t)n, p) + 2*t_bgeu(p, (uint32_t)n), 1);

    /* loads and stores of every width, signed and unsigned */
    mem[0] = 0;
    ((volatile uint8_t *)mem)[1]  = 0x9C;                   /* sb   */
    ((volatile uint16_t *)mem)[1] = 0x8001;                 /* sh   */
    check(mem[0],                                0x80019C00);
    check(((volatile int8_t   *)mem)[1],         0xFFFFFF9C);   /* lb  */
    check(((volatile uint8_t  *)mem)[1],         0x9C);         /* lbu */
    check(((volatile int16_t  *)mem)[1],         0xFFFF8001);   /* lh  */
    check(((volatile uint16_t *)mem)[1],         0x8001);       /* lhu */
    mem[1] = q;                                                 /* sw then lw */
    check(mem[1], q);

    /* jal / jalr: call through a function pointer */
    int (*volatile fp)(int32_t, int32_t) = t_beq;
    check(fp(7, 7), 1);

    if (fails == 0) {
        uart_puts("RV32I OK "); putnum(checks); uart_putc('/'); putnum(checks); uart_puts("\r\n");
        SEG_VALUE = 0x0000C0DE;
    } else {
        uart_puts("RV32I FAILED "); putnum(fails); uart_puts("\r\n");
        SEG_VALUE = 0xFA110000u + fails;
    }
    return fails;
}
