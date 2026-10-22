/*
 * image_echo.c - receives a 784-byte MNIST test image over UART,
 * counts non-zero 32-bit words, and draws the digit back as ASCII text.
 *
 * Week 3 (Vidhathri).
 * Simulation:
 *   sh tools/run_soc.sh image_echo "nonzero_words=45/196" i tests/vectors/mnist_test0.hex
 */
#include "mmio.h"
#include "print.h"

#define IMG_BYTES 784
#define IMG_WORDS (IMG_BYTES / 4)

static uint8_t img[IMG_BYTES] __attribute__((aligned(4)));

int main(void)
{
    uart_puts("image_echo ready: send 'i' then 784 bytes\r\n");

    for (;;) {
        uint8_t c;
        do {
            c = uart_getc();
        } while (c != 'i');

        for (int i = 0; i < IMG_BYTES; i++) {
            img[i] = uart_getc();
        }

        // Draw the 28x28 image back as text over UART
        for (int r = 0; r < 28; r++) {
            for (int col = 0; col < 28; col++) {
                uint8_t p = img[r * 28 + col];
                uart_putc(p > 128 ? '#' : (p > 0 ? '.' : ' '));
            }
            uart_puts("\r\n");
        }

        // Count non-zero 32-bit words (4 bytes per word)
        const uint32_t *words = (const uint32_t *)img;
        uint32_t nonzero_words = 0;
        for (int i = 0; i < IMG_WORDS; i++) {
            if (words[i] != 0) {
                nonzero_words++;
            }
        }

        uart_puts("nonzero_words=");
        putdec(nonzero_words);
        uart_puts("/196\r\n");

        SEG_VALUE = nonzero_words;
    }

    return 0;
}
