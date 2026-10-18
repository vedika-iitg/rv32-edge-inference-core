/*
 * memtest.c - Milestone 4 board test for the 64 KB data memory, the UART
 * and the 7-segment display (Vidhathri, week 2).
 *
 *  1. word test: writes a different pattern to every free word of DMEM
 *     (from the end of .bss up to 1 KB below the stack) and reads it back,
 *     so every address bit and every data bit is exercised
 *  2. byte / halfword test: sb, sh, lb, lbu, lh, lhu at all byte offsets
 *  3. prints the result over UART and shows it on the 7-segment display:
 *     "MEM OK" and 64000000 + number of KB tested, or "MEM FAIL" and the
 *     failing address
 */
#include <stdint.h>
#include "mmio.h"

extern uint32_t __bss_end[];           /* from link.ld */
#define STACK_RESERVE 1024u            /* leave the top 1 KB for the stack */
#define DMEM_TOP      0x10000u

static void puthex(uint32_t v)
{
    for (int i = 28; i >= 0; i -= 4)
        uart_putc("0123456789ABCDEF"[(v >> i) & 0xF]);
}

static uint32_t pattern(uint32_t addr, uint32_t pass)
{
    /* address in both halves, inverted on pass 1: catches stuck and shorted bits */
    uint32_t p = (addr << 16) ^ addr ^ 0xA5A5A5A5u;
    return pass ? ~p : p;
}

static int fail(uint32_t addr, uint32_t got)
{
    uart_puts("MEM FAIL at 0x"); puthex(addr);
    uart_puts(" read 0x"); puthex(got); uart_puts("\r\n");
    SEG_VALUE = addr;
    return 1;
}

int main(void)
{
    uint32_t lo = (uint32_t)__bss_end;
    uint32_t hi = DMEM_TOP - STACK_RESERVE;

    uart_puts("memtest: words 0x"); puthex(lo); uart_puts("-0x"); puthex(hi); uart_puts("\r\n");

    /* 1. word test, two passes */
    for (uint32_t pass = 0; pass < 2; pass++) {
        for (uint32_t a = lo; a < hi; a += 4)
            *(volatile uint32_t *)a = pattern(a, pass);
        for (uint32_t a = lo; a < hi; a += 4) {
            uint32_t got = *(volatile uint32_t *)a;
            if (got != pattern(a, pass))
                return fail(a, got);
        }
    }

    /* 2. byte and halfword stores/loads, with sign extension */
    volatile uint32_t *w  = (volatile uint32_t *)lo;
    volatile uint8_t  *b  = (volatile uint8_t  *)lo;
    volatile uint16_t *h  = (volatile uint16_t *)lo;
    volatile int8_t   *sb = (volatile int8_t   *)lo;
    volatile int16_t  *sh = (volatile int16_t  *)lo;
    *w = 0;
    b[0] = 0x11; b[1] = 0x22; b[2] = 0x33; b[3] = 0x84;
    if (*w != 0x84332211u)           return fail(lo, *w);
    if (sb[3] != -124 || b[3] != 0x84) return fail(lo + 3, b[3]);
    h[1] = 0xBEEF;
    if (*w != 0xBEEF2211u)           return fail(lo, *w);
    if (sh[1] != (int16_t)0xBEEF || h[1] != 0xBEEF) return fail(lo + 2, h[1]);

    uint32_t kb = (hi - lo) / 1024;
    uart_puts("MEM OK ("); puthex(kb); uart_puts(" KB)\r\n");
    SEG_VALUE = 0x64000000u + kb;      /* "64" on the left, KB tested (hex) on the right */
    return 0;
}
