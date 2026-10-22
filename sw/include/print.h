/*
 * print.h - number printing over the UART, shared by the week-3 tests.
 * putdec divides by 10, which RV32I has no instruction for: gcc calls
 * libgcc's __udivsi3 (a software loop). Fine for printing, never time it.
 */
#ifndef PRINT_H
#define PRINT_H

#include <stdint.h>
#include "mmio.h"

static inline void puthex(uint32_t v)
{
    for (int i = 28; i >= 0; i -= 4)
        uart_putc("0123456789ABCDEF"[(v >> i) & 0xF]);
}

static inline void putdec(uint32_t v)
{
    char buf[10];
    int n = 0;
    do { buf[n++] = '0' + v % 10; v /= 10; } while (v);
    while (n) uart_putc(buf[--n]);
}

/* "name=value\r\n" */
static inline void putkv(const char *name, uint32_t v)
{
    uart_puts(name); uart_putc('='); putdec(v); uart_puts("\r\n");
}

#endif /* PRINT_H */
