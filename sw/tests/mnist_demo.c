/*
 * mnist_demo.c - the mini-demo program: handwritten-digit recognition on
 * NeuroRV, the same image run by four engines so the audience sees the
 * speedup of each hardware feature, measured by our own counters.
 *
 *   engine   what runs                                          layer 1
 *   plain    RV32I only: libgcc __mulsi3 for every multiply      C
 *   dot4     dot4 (4 MACs per instruction), loops closed by bne  C
 *   loop     dot4 + hardware loop + rqrelu + argmax              asm (lp.setup)
 *   sparse   loop + zero-skip: only the non-zero 4-pixel words   asm (lp.setup)
 * All four must give the same 32 hidden values and the same digit; a line
 * says MISMATCH if not.
 *
 * INPUT (how the hardware takes input)
 *   laptop  USB-UART at 115200 8N1 (demo/studio in Chrome, or
 *           tools/send_image.py). One command byte, then 784 raw pixel bytes
 *           (0 = background, 255 = ink, row by row):
 *             i  all four engines            f  sparse engine only (fast)
 *             t  the 10 built-in test images, all four engines
 *   board   SW3..SW0 pick a built-in test image (0-9), SW5..SW4 pick the
 *           engine (0 plain, 1 dot4, 2 loop, 3 sparse); BTNC runs it, BTNR
 *           runs all four one after the other (a "race" on the 7-seg)
 *
 * OUTPUT (how the result is displayed)
 *   7-seg   leftmost digit = the prediction, right 7 digits = cycles of the
 *           engine, in decimal (plain 3869993 ... sparse about 13000)
 *   LEDs    LED13..LED0 = confidence bar: (best - second best score) / 512,
 *           at least 1 LED. With SW15 up they show the PC instead (debug)
 *   UART    machine-readable lines for the laptop dashboard:
 *             IMG <non-zero words> <ink pixels>
 *             ENG <name> <cycles> <instret> <dot4 count> <digit>
 *             HID <32 hidden values as 64 hex characters>
 *             SCO <10 output scores, signed decimal>
 *             RESULT DIGIT=<d> [MISMATCH]
 *
 * CPU RESET does not reload DMEM, so every global this program writes is set
 * in code before use (week-2 matvec lesson).
 * Simulation: sh tools/run_soc.sh mnist_demo "DEMO OK" t
 * Mini demo: Bhuvana (engines, protocol), Yukta (mnist_demo_asm.S).
 */
#include <stdint.h>
#include "mmio.h"
#include "print.h"
#include "neurorv.h"
#include "mnist_model.h"
#include "mnist_images.h"

void layer1_hwloop(const uint32_t *x, const uint32_t *w, const int32_t *b, uint8_t *h);
void layer1_sparse(const uint32_t *list, int n, const uint32_t *w, const int32_t *b, uint8_t *h);

enum { ENG_PLAIN, ENG_DOT4, ENG_LOOP, ENG_SPARSE, N_ENG };
static const char *const ENG_NAME[N_ENG] = { "plain", "dot4", "loop", "sparse" };

static uint32_t user_img[196];          /* image received over the UART */
static uint32_t list[2 * 196];          /* zero-skip list {word, byte offset} */
static uint32_t hid[N_ENG][8];          /* 32 hidden bytes per engine */
static int32_t  sco[N_ENG][10];         /* 10 output scores per engine */
static int      nz_words;               /* non-zero words of the last sparse run */

/* ------------------------------------------------------------------ plain */
static int infer_plain(const uint32_t *img, uint8_t *h, int32_t *s)
{
    const uint8_t *x = (const uint8_t *)img;
    const int8_t  *w1 = (const int8_t *)W1, *w2 = (const int8_t *)W2;
    for (int j = 0; j < 32; j++) {
        int32_t acc = B1[j];
        for (int i = 0; i < 784; i++)
            acc += (int32_t)x[i] * w1[j * 784 + i];
        int32_t v = (int32_t)(((int64_t)acc * M_REQ) >> S_REQ);
        h[j] = v < 0 ? 0 : v > 127 ? 127 : v;
    }
    int best = 0;
    for (int k = 0; k < 10; k++) {
        int32_t acc = B2[k];
        for (int j = 0; j < 32; j++)
            acc += (int32_t)h[j] * w2[k * 32 + j];
        s[k] = acc;
        if (acc > s[best]) best = k;            /* strict >: first index on a tie */
    }
    return best;
}

/* ------------------------------------------------------------------- dot4 */
static int infer_dot4(const uint32_t *img, uint8_t *h, int32_t *s)
{
    for (int j = 0; j < 32; j++) {
        const uint32_t *w = &W1[j * 196];
        int32_t acc = B1[j];
        for (int i = 0; i < 196; i++)
            acc = dot4(acc, img[i], w[i]);
        int32_t v = (int32_t)(((int64_t)acc * M_REQ) >> S_REQ);
        h[j] = v < 0 ? 0 : v > 127 ? 127 : v;
    }
    const uint32_t *hw = (const uint32_t *)h;
    int best = 0;
    for (int k = 0; k < 10; k++) {
        int32_t acc = B2[k];
        for (int i = 0; i < 8; i++)
            acc = dot4(acc, hw[i], W2[k * 8 + i]);
        s[k] = acc;
        if (acc > s[best]) best = k;
    }
    return best;
}

/* layer 2 for loop/sparse: dot4 for the MACs, the argmax instruction for the
 * answer. argmax compares 16-bit scores; ours stay within -21,575..18,845 on
 * the test set, but a strange drawing could go further, so clamp first. */
static int layer2_hw(const uint8_t *h, int32_t *s)
{
    const uint32_t *hw = (const uint32_t *)h;
    uint32_t st = ARGMAX_INIT;
    for (int k = 0; k < 10; k++) {
        int32_t acc = B2[k];
        for (int i = 0; i < 8; i++)
            acc = dot4(acc, hw[i], W2[k * 8 + i]);
        s[k] = acc;
        int32_t c = acc > 32767 ? 32767 : acc < -32768 ? -32768 : acc;
        st = argmax_step(st, c, k);
    }
    return ARGMAX_INDEX(st);
}

static int infer_loop(const uint32_t *img, uint8_t *h, int32_t *s)
{
    layer1_hwloop(img, W1, B1, h);
    return layer2_hw(h, s);
}

static int infer_sparse(const uint32_t *img, uint8_t *h, int32_t *s)
{
    int n = 0;
    for (int i = 0; i < 196; i++)
        if (img[i]) { list[2 * n] = img[i]; list[2 * n + 1] = 4 * i; n++; }
    nz_words = n;
    if (n == 0) { list[0] = 0; list[1] = 0; n = 1; }   /* blank image: one zero word (count 0 would run once anyway) */
    layer1_sparse(list, n, W1, B1, h);
    return layer2_hw(h, s);
}

typedef int (*engine_fn)(const uint32_t *, uint8_t *, int32_t *);
static const engine_fn ENGINE[N_ENG] = { infer_plain, infer_dot4, infer_loop, infer_sparse };

/* ------------------------------------------------------------- output */
static void putsdec(int32_t v)
{
    if (v < 0) { uart_putc('-'); v = -v; }
    putdec((uint32_t)v);
}

static void puthex2(uint32_t v)
{
    uart_putc("0123456789ABCDEF"[(v >> 4) & 0xF]);
    uart_putc("0123456789ABCDEF"[v & 0xF]);
}

/* 7-seg: digit on the left, cycles as 7 decimal digits on the right */
static void show(int digit, uint32_t cycles)
{
    if (cycles > 9999999) cycles = 9999999;
    uint32_t v = 0;
    for (int i = 0; i < 7; i++) { v |= (cycles % 10) << (4 * i); cycles /= 10; }
    SEG_VALUE = ((uint32_t)digit << 28) | v;
}

/* LEDs: confidence bar from the gap between the two best scores */
static void confidence(const int32_t *s, int digit)
{
    int32_t second = -2147483647;
    for (int k = 0; k < 10; k++)
        if (k != digit && s[k] > second) second = s[k];
    int32_t n = ((s[digit] - second) >> 9) + 1;
    if (n > 14) n = 14;
    if (n < 1) n = 1;
    IO_LED = (1u << n) - 1;
}

/* run one engine, timed by the cycle, instret and dot4 counters */
static int run(int e, const uint32_t *img, int print)
{
    uint32_t c0 = read_cycles(), i0 = read_instret(), d0 = read_dot4_count();
    int d = ENGINE[e](img, (uint8_t *)hid[e], sco[e]);
    uint32_t c = read_cycles() - c0, ir = read_instret() - i0, dc = read_dot4_count() - d0;
    if (print) {
        uart_puts("ENG "); uart_puts(ENG_NAME[e]);
        uart_putc(' '); putdec(c); uart_putc(' '); putdec(ir);
        uart_putc(' '); putdec(dc); uart_putc(' '); putdec(d); uart_puts("\r\n");
    }
    show(d, c);
    confidence(sco[e], d);
    return d;
}

/* all engines from `first` on; returns the digit, and *ok = 1 if every
 * engine gave the same digit and hidden values as the last one */
static int classify(const uint32_t *img, int first, int *ok_out)
{
    int ink = 0;
    const uint8_t *px = (const uint8_t *)img;
    for (int i = 0; i < 784; i++) ink += px[i] != 0;
    int dig[N_ENG];
    for (int e = first; e < N_ENG; e++) dig[e] = run(e, img, 1);
    int ok = 1;
    for (int e = first; e < N_ENG - 1; e++) {
        if (dig[e] != dig[N_ENG - 1]) ok = 0;
        for (int i = 0; i < 8; i++) if (hid[e][i] != hid[N_ENG - 1][i]) ok = 0;
    }
    uart_puts("IMG "); putdec(nz_words); uart_putc(' '); putdec(ink); uart_puts("\r\n");
    uart_puts("HID ");
    const uint8_t *h = (const uint8_t *)hid[N_ENG - 1];
    for (int j = 0; j < 32; j++) puthex2(h[j]);
    uart_puts("\r\nSCO");
    for (int k = 0; k < 10; k++) { uart_putc(' '); putsdec(sco[N_ENG - 1][k]); }
    uart_puts("\r\nRESULT DIGIT="); putdec(dig[N_ENG - 1]);
    uart_puts(ok ? "\r\n" : " MISMATCH\r\n");
    if (ok_out) *ok_out = ok;
    return dig[N_ENG - 1];
}

static void receive_image(void)
{
    uint8_t *b = (uint8_t *)user_img;
    for (int i = 0; i < 784; i++)
        b[i] = uart_getc() >> 1;                /* 0..255 -> 0..127, as in training */
}

static void test_images(void)
{
    int bad = 0;
    for (int n = 0; n < N_IMAGES; n++) {
        uart_puts("image "); putdec(FIRST_IMAGE + n);
        uart_puts(" label "); putdec(LABEL[n]); uart_puts("\r\n");
        int ok;
        int d = classify(&IMAGES[n * 196], ENG_PLAIN, &ok);   /* (SEG_VALUE is write-only: never read it back) */
        if (!ok) bad++;
        if (d != EXPECT[n]) { uart_puts("EXPECT MISMATCH\r\n"); bad++; }
    }
    uart_puts(bad ? "DEMO FAILED\r\n" : "DEMO OK\r\n");
}

/* busy-wait about ms milliseconds at 50 MHz (only used for the board race) */
static void wait_ms(uint32_t ms)
{
    uint32_t c0 = read_cycles();
    while (read_cycles() - c0 < ms * 50000u)
        ;
}

static void board_buttons(uint32_t p)
{
    uint32_t sw = IO_SW;
    int idx = sw & 0xF;
    if (idx >= N_IMAGES) idx = N_IMAGES - 1;
    const uint32_t *img = &IMAGES[idx * 196];
    uart_puts("BTN image "); putdec(FIRST_IMAGE + idx); uart_puts("\r\n");
    if (p & BTN_C) {
        run((sw >> 4) & 3, img, 1);
    } else if (p & BTN_R) {                     /* race: each engine for 1.5 s */
        for (int e = 0; e < N_ENG; e++) { run(e, img, 1); wait_ms(1500); }
    }
}

int main(void)
{
    IO_LED = 0;
    SEG_VALUE = 0;
    nz_words = 0;
    IO_PRESSED = 0x1F;                          /* forget presses from before reset */
    uart_puts("NEURORV DEMO ready: i/f + 784 bytes, t = test images\r\n");
    for (;;) {
        if (uart_rx_ready()) {
            uint8_t c = uart_getc();
            if (c == 'i')      { receive_image(); classify(user_img, ENG_PLAIN, 0); }
            else if (c == 'f') { receive_image(); classify(user_img, ENG_SPARSE, 0); }
            else if (c == 't') test_images();
            else if (c == '\r' || c == '\n' || c == '?')
                uart_puts("NEURORV DEMO ready: i/f + 784 bytes, t = test images\r\n");
        }
        uint32_t p = IO_PRESSED;
        if (p) { IO_PRESSED = p; board_buttons(p); }   /* write 1s to clear */
    }
}
