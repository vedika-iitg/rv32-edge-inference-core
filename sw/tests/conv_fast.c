/*
 * conv_fast.c - the 3x3 convolution layer of sw/include/conv.h three ways,
 * each timed with rdcycle (week 4, Vidhathri):
 *   plain  exactly conv.c: 9 software multiplies (__mulsi3) per output
 *   dot4   DOT4 in ordinary C loops: 3 dot4 per output, one per kernel row
 *          (each kernel row packed into one word, see below); requantise +
 *          ReLU in C
 *   loop   + the hardware loop and rqrelu, in assembly (conv_fast_asm.S)
 * All three must give the same 676 bytes, and the same CHECK as
 * tools/conv_ref.py. Only then does it print "conv CHECK=" and "CONV OK".
 *
 * The alignment problem: output (r, c) needs pixels c, c+1, c+2 of rows r,
 * r+1 and r+2, each as one word for dot4. But lw needs an address that is a
 * multiple of 4, and c can be any number. An image row is 28 bytes = 7 whole
 * words, so word q of a row holds pixels 4q..4q+3. Two tricks cover all c:
 *   - move the KERNEL, not the image: with the 3 weights in lanes 0-2, word q
 *     gives output 4q; with them in lanes 1-3, the same word gives 4q+1
 *   - for 4q+2 and 4q+3, ONE copy of the image shifted by 2 pixels (word q of
 *     the copy = pixels 4q+2..4q+5), and the same two kernels
 * So every word that is loaded feeds two outputs. (fir_fast.c needs 4 copies
 * because its 8 taps fill two whole words; a 3-weight row leaves a lane free.)
 * The copy is made with halfword shifts, copy word k = (w[k] >> 16) |
 * (w[k+1] << 16), and making it (196 words) is INCLUDED in the timed part.
 *
 * On the terminal, type a digit 0-9 to pick a built-in test image. The
 * 7-segment display shows the CHECK (BAD0BAD0 if the versions disagree).
 * Simulation: sh tools/run_soc.sh conv_fast "$(python3 tools/conv_ref.py 0)" 0
 */
#include <stdint.h>
#include "mmio.h"
#include "print.h"
#include "neurorv.h"
#include "conv.h"

static uint8_t  out[3][CONV_N];                 /* one result per version */
static uint32_t x2[196];                        /* the image shifted by 2 pixels */
static uint32_t kw[6];                          /* kernel rows in lanes 0-2, then 1-3 */

/* the loop engine, conv_fast_asm.S: outputs s and s+1 of every 4 */
void conv_pairs(const uint32_t *src, uint8_t *o, const uint32_t *k, int pairs_per_row);

/* ---------------- plain: exactly conv.c ---------------- */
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

/* ---------------- kernel words and the shifted copy ---------------- */
static void pack_kernel(void)
{
    for (int i = 0; i < 3; i++) {
        kw[i] = (uint8_t)CONV_K[i][0] | (uint8_t)CONV_K[i][1] << 8 | (uint32_t)(uint8_t)CONV_K[i][2] << 16;
        kw[i + 3] = kw[i] << 8;                 /* the same row in lanes 1-3 */
    }
}

static void make_copy(const uint32_t *w)        /* x2 word k = pixels 4k+2 .. 4k+5 */
{
    uint32_t *d = x2;
    for (int k = 0; k < 48; k++, w += 4, d += 4) {  /* 4 words per pass: fewer branches */
        uint32_t a = w[0], b = w[1], c = w[2], e = w[3], f = w[4];
        d[0] = a >> 16 | b << 16;
        d[1] = b >> 16 | c << 16;
        d[2] = c >> 16 | e << 16;
        d[3] = e >> 16 | f << 16;
    }
    d[0] = w[0] >> 16 | w[1] << 16;                 /* the last 4 words: nothing */
    d[1] = w[1] >> 16 | w[2] << 16;                 /* follows the image */
    d[2] = w[2] >> 16 | w[3] << 16;
    d[3] = w[3] >> 16;
}

/* ---------------- dot4: C loops, 3 dot4 per output ---------------- */
static inline uint8_t win(const uint32_t *p, const uint32_t *k)  /* rows 7 words apart */
{
    int32_t acc = dot4(0, p[0], k[0]);
    acc = dot4(acc, p[7], k[1]);
    acc = dot4(acc, p[14], k[2]);
    return conv_requant(acc);
}

static void conv_dot4(const uint8_t *x, uint8_t *o)
{
    const uint32_t *img = (const uint32_t *)x;
    pack_kernel();
    make_copy(img);
    for (int r = 0; r < CONV_OUT; r++, img += 7, o += CONV_OUT) {
        const uint32_t *cp = x2 + (r << 3) - r;     /* row r of the copy: 7r */
        for (int q = 0; q < 7; q++) {
            o[(q << 2)]     = win(img + q, kw);
            o[(q << 2) + 1] = win(img + q, kw + 3);
            if (q < 6) {
                o[(q << 2) + 2] = win(cp + q, kw);
                o[(q << 2) + 3] = win(cp + q, kw + 3);
            }
        }
    }
}

/* ---------------- loop: hardware loop + rqrelu (assembly) ---------------- */
static void conv_loop(const uint8_t *x, uint8_t *o)
{
    pack_kernel();
    make_copy((const uint32_t *)x);
    conv_pairs((const uint32_t *)x, o, kw, 7);      /* c = 4q, 4q+1 */
    conv_pairs(x2, o + 2, kw, 6);                   /* c = 4q+2, 4q+3 */
}

static const char *const NAME[3] = {"plain", "dot4 ", "loop "};

int main(void)
{
    for (;;) {
        uart_puts("\r\nconv_fast, 3x3 filter on a test image (plain, dot4, loop): 0-9 > ");
        char k = uart_getc();
        uart_putc(k);
        uart_puts("\r\n");
        if (k < '0' || k > '9')
            continue;
        const uint8_t *x = conv_image(k - '0');

        uint32_t cyc[3], check[3];
        for (int e = 0; e < 3; e++) {
            for (int i = 0; i < CONV_N; i++) out[e][i] = 0xEE;   /* so stale data cannot pass */
            uint32_t c0 = read_cycles();
            if (e == 0) conv_plain(x, out[0]);
            else if (e == 1) conv_dot4(x, out[1]);
            else conv_loop(x, out[2]);
            cyc[e] = read_cycles() - c0;
            check[e] = conv_check(out[e]);
        }

        conv_art(x, out[2]);
        for (int e = 0; e < 3; e++) {
            uart_puts("ENG "); uart_puts(NAME[e]); uart_puts(" cycles="); putdec(cyc[e]);
            uart_puts(" speedup="); putdec((cyc[0] + (cyc[e] >> 1)) / cyc[e]);
            uart_puts("x check="); puthex(check[e]); uart_puts("\r\n");
        }
        int ok = check[0] == check[1] && check[0] == check[2];
        if (ok) {
            uart_puts("conv CHECK="); puthex(check[2]); uart_puts("\r\nCONV OK\r\n");
        } else
            uart_puts("CONV FAILED: the versions disagree\r\n");
        SEG_VALUE = ok ? check[2] : 0xBAD0BAD0u;
    }
}
