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

/* Board I/O (mini demo): base address 0xB0000000, rtl/board_io.v */
#define IO_LED        REG32(0xB0000000u)  /* LED13..LED0 in bits 13:0 */
#define IO_SW         REG32(0xB0000004u)  /* SW15..SW0 */
#define IO_BTN        REG32(0xB0000008u)  /* buttons held now */
#define IO_PRESSED    REG32(0xB000000Cu)  /* buttons pressed since cleared; write 1s to clear */
#define BTN_C 0x01u
#define BTN_R 0x02u
#define BTN_L 0x04u
#define BTN_D 0x08u
#define BTN_U 0x10u

static inline int uart_rx_ready(void)
{
    return (UART_STATUS & UART_RX_VALID) != 0;
}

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