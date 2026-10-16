/*
 * mmio.h - memory-mapped I/O addresses for NeuroRV.
 * Register definitions follow docs/memory_map.md.
 */
#ifndef MMIO_H
#define MMIO_H

#include <stdint.h>

#define REG32(addr) (*(volatile uint32_t *)(addr))

/* UART: base address 0x90000000 */
#define UART_TXDATA   REG32(0x90000000u)  /* Write byte to transmit */
#define UART_STATUS   REG32(0x90000004u)  /* Bit 0: TX ready; bit 1: RX valid */
#define UART_RXDATA   REG32(0x90000008u)  /* Read received byte */
#define UART_TX_READY 0x1u
#define UART_RX_VALID 0x2u

/* Seven-segment display: base address 0xA0000000 */
#define SEG_VALUE     REG32(0xA0000000u)  /* Eight hexadecimal digits */

static inline void uart_putc(char c)
{
    while (!(UART_STATUS & UART_TX_READY))
        ;
    UART_TXDATA = (uint8_t)c;
}

static inline void uart_puts(const char *s)
{
    while (*s)
        uart_putc(*s++);
}

static inline uint8_t uart_getc(void)
{
    while (!(UART_STATUS & UART_RX_VALID))
        ;
    return (uint8_t)UART_RXDATA;
}

#endif /* MMIO_H */