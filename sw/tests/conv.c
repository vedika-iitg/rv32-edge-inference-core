/*
 * conv.c - the 3x3 convolution layer of sw/include/conv.h in PLAIN RV32I
 * (week 4, Vidhathri). It is the "before" number for conv_fast.c, as fir.c
 * is for fir_fast.c: 9 multiplies per output, and each one is a call to
 * libgcc's __mulsi3, because RV32I has no multiply instruction.
 *
 * On the terminal, type a digit 0-9: the program convolves that built-in test
 * image and prints the input and the output as text pictures, the cycle count
 * and the CHECK. The 7-segment display shows the CHECK.
 * tools/conv_ref.py <digit> prints the CHECK it must print.
 * Simulation: sh tools/run_soc.sh conv "$(python3 tools/conv_ref.py 0)" 0
 */
#include <stdint.h>
#include "mmio.h"
#include "print.h"
#include "neurorv.h"
#include "conv.h"

static uint8_t out[CONV_N];

/* acc = sum K[i][j] * x[r+i][c+j], written the way anyone would write it */
static void conv_plain(const uint8_t *x, uint8_t *o)
{
    for (int r = 0; r < CONV_OUT; r++)
        for (int c = 0; c < CONV_OUT; c++) {
            int32_t acc = 0;
            for (int i = 0; i < 3; i++)
                for (int j = 0; j < 3; j++)
                    acc += CONV_K[i][j] * x[(r + i) * CONV_IN + c + j];
            *o++ = conv_requant(acc);
        }
}

int main(void)
{
    for (;;) {
        uart_puts("\r\nconv (plain RV32I), 3x3 filter on a test image: 0-9 > ");
        char k = uart_getc();
        uart_putc(k);
        uart_puts("\r\n");
        if (k < '0' || k > '9')
            continue;
        const uint8_t *x = conv_image(k - '0');

        uint32_t c0 = read_cycles();
        conv_plain(x, out);
        uint32_t cycles = read_cycles() - c0;

        uint32_t check = conv_check(out);
        conv_art(x, out);
        uart_puts("plain cycles="); putdec(cycles); uart_puts("\r\n");
        uart_puts("conv CHECK="); puthex(check); uart_puts("\r\n");
        SEG_VALUE = check;
    }
}
