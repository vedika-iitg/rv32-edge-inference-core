/*
 * mnist.c - handwritten-digit recognition on NeuroRV: the 784-32-10 int8
 * network of train_mnist_int8.py, run two ways and timed with rdcycle.
 * This is the program of the MINIMUM SYSTEM (abstract: "MNIST on the board:
 * plain RV32I vs DOT4, digit on 7-segment + PC terminal").
 *
 *   plain   every multiply is libgcc __mulsi3 (RV32I has no MUL), requantise
 *           with a 64-bit software multiply
 *   dot4    hidden layer and output layer with dot4 (4 MACs per instruction);
 *           requantise and argmax still in C, so this needs only M5 hardware
 *
 * The Goal version (hardware loop + rqrelu + argmax + zero-skip) is week 4.
 *
 * Commands, one key on the UART terminal (115200 8N1):
 *   t   the built-in test images (sw/include/mnist_images.h), both ways
 *   d   the built-in test images, dot4 only (fast; used in simulation)
 *   i   then 784 raw pixel bytes (0..255, row by row): your own image,
 *       sent by tools/send_image.py; prints DIGIT=n
 * Every result line is checked against what Python predicts (EXPECT).
 * 7-segment: leftmost digit = the predicted digit, right 5 = dot4 cycles (hex).
 *
 * Data: sw/include/mnist_model.h and mnist_images.h, made by
 * tools/gen_mnist_header.py from exported_weights/ (25.4 KB of weights in DMEM).
 * Simulation: sh tools/run_soc.sh mnist "MNIST OK" d
 */
#include <stdint.h>
#include "mmio.h"
#include "print.h"
#include "neurorv.h"
#include "mnist_model.h"
#include "mnist_images.h"

static uint32_t user_img[196];                  /* image received over the UART */

/* ---------------------------------------------------------------- plain */
static int infer_plain(const uint32_t *img)
{
    const uint8_t *x = (const uint8_t *)img;    /* pixel i = byte i (little endian) */
    const int8_t  *w1 = (const int8_t *)W1, *w2 = (const int8_t *)W2;
    uint8_t h[32];
    for (int j = 0; j < 32; j++) {
        int32_t acc = B1[j];
        for (int i = 0; i < 784; i++)
            acc += (int32_t)x[i] * w1[j * 784 + i];
        int32_t v = (int32_t)(((int64_t)acc * M_REQ) >> S_REQ);
        h[j] = v < 0 ? 0 : v > 127 ? 127 : v;
    }
    int best = 0; int32_t bestv = 0;
    for (int k = 0; k < 10; k++) {
        int32_t acc = B2[k];
        for (int j = 0; j < 32; j++)
            acc += (int32_t)h[j] * w2[k * 32 + j];
        if (k == 0 || acc > bestv) { bestv = acc; best = k; }   /* strict >: first index on a tie */
    }
    return best;
}

/* ----------------------------------------------------------------- dot4 */
static int infer_dot4(const uint32_t *img)
{
    uint32_t h[8];                              /* 32 hidden values, 4 per word */
    uint8_t *hb = (uint8_t *)h;
    for (int j = 0; j < 32; j++) {
        const uint32_t *w = &W1[j * 196];
        int32_t acc = B1[j];
        for (int i = 0; i < 196; i++)
            acc = dot4(acc, img[i], w[i]);      /* 4 pixels x 4 weights */
        int32_t v = (int32_t)(((int64_t)acc * M_REQ) >> S_REQ);
        hb[j] = v < 0 ? 0 : v > 127 ? 127 : v;
    }
    int best = 0; int32_t bestv = 0;
    for (int k = 0; k < 10; k++) {
        int32_t acc = B2[k];
        for (int i = 0; i < 8; i++)
            acc = dot4(acc, h[i], W2[k * 8 + i]);
        if (k == 0 || acc > bestv) { bestv = acc; best = k; }
    }
    return best;
}

static int run(const char *name, int (*f)(const uint32_t *), const uint32_t *img, uint32_t *cyc)
{
    uint32_t c0 = read_cycles();
    int d = f(img);
    *cyc = read_cycles() - c0;
    uart_puts(name); uart_puts("DIGIT="); putdec(d);
    uart_puts(" cycles="); putdec(*cyc);
    return d;
}

static int failures;

static void test_images(int with_plain)
{
    for (int n = 0; n < N_IMAGES; n++) {
        const uint32_t *img = &IMAGES[n * 196];
        uint32_t cp = 0, cd;
        uart_puts("image "); putdec(FIRST_IMAGE + n);
        uart_puts(" label "); putdec(LABEL[n]); uart_puts(": ");
        if (with_plain) {
            int p = run("plain ", infer_plain, img, &cp);
            if (p != EXPECT[n]) { uart_puts(" MISMATCH"); failures++; }
            uart_puts(" | ");
        }
        int d = run("dot4 ", infer_dot4, img, &cd);
        if (d != EXPECT[n]) { uart_puts(" MISMATCH"); failures++; }
        if (with_plain) { uart_puts(" | speedup="); putdec((cp + cd / 2) / cd); uart_putc('x'); }
        uart_puts("\r\n");
        SEG_VALUE = ((uint32_t)d << 28) | (cd & 0xFFFFF);
    }
    uart_puts(failures ? "MNIST FAILED\r\n" : "MNIST OK\r\n");
}

static void user_image(void)
{
    uint8_t *b = (uint8_t *)user_img;
    for (int i = 0; i < 784; i++)
        b[i] = uart_getc() >> 1;                /* same input scaling as training */
    uint32_t cp, cd;
    int p = run("plain ", infer_plain, user_img, &cp);
    uart_puts(" | ");
    int d = run("dot4 ", infer_dot4, user_img, &cd);
    uart_puts("\r\n");
    uart_puts(p == d ? "RESULT DIGIT=" : "RESULT MISMATCH DIGIT="); putdec(d); uart_puts("\r\n");
    SEG_VALUE = ((uint32_t)d << 28) | (cd & 0xFFFFF);
}

int main(void)
{
    for (;;) {
        failures = 0;                           /* per command */
        uart_puts("MNIST ready: t = test images, d = dot4 only, i = send an image\r\n");
        uint8_t c = uart_getc();
        if (c == 't') test_images(1);
        else if (c == 'd') test_images(0);
        else if (c == 'i') user_image();
    }
}
