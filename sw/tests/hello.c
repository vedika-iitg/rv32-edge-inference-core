#include "mmio.h"

int main(void)
{
    uart_puts("hello\r\n");

    for (;;) {
        uint8_t c = uart_getc();
        SEG_VALUE = c;
        uart_putc((char)c);
    }

    return 0;
}
