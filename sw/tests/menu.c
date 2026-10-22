/*
 * menu.c - ALL week-3 board tests in ONE bitstream (week 3, Yukta).
 * Switching programs normally means re-synthesising in Vivado (the program
 * is inside the BRAM contents of the bitstream). `make menu` links every
 * test below into one image instead; pick one with a key on the terminal.
 * Each test is its own .c file compiled with -Dmain=<name>_main, so its
 * static helpers stay private to it.
 *
 * Not in the menu: memtest (it overwrites all of DMEM, including the MNIST
 * weights), hello and rv32i_test (with it the menu no longer fits in the
 * 16 KB IMEM). Run those as separate bitstreams; key 0 says so.
 * image_echo and mnist never return: press CPU RESET to come back here.
 * Test 4 (nn_ops: rqrelu/relu/argmax) lights the exception LED until
 * Bhuvana's B9 commit is in the bitstream.
 */
#include "mmio.h"

/* weak: a test that is not in this build (file not committed yet) is a
   null pointer instead of a link error */
#define TEST(name) int name(void) __attribute__((weak))
TEST(rv32i_test_main); TEST(counters_test_main); TEST(dot4_test_main);
TEST(hwloop_test_main); TEST(nn_ops_test_main); TEST(matvec_dot4_main);
TEST(fir_fast_main);    TEST(image_echo_main);  TEST(mnist_main);

static int (*const tests[9])(void) = {
    rv32i_test_main, counters_test_main, dot4_test_main, hwloop_test_main,
    nn_ops_test_main, matvec_dot4_main, fir_fast_main, image_echo_main, mnist_main
};

int main(void)
{
    for (;;) {
        uart_puts("\r\nNeuroRV week 3 tests: 1 counters  2 dot4  3 hwloop  4 nn_ops\r\n"
                  "  5 matvec  6 fir  7 image_echo  8 mnist   (key) > ");
        char c = uart_getc();
        uart_putc(c);
        uart_puts("\r\n");
        if (c < '0' || c > '8')
            continue;
        int (*f)(void) = tests[c - '0'];
        if (!f) {
            uart_puts("not in this build (its .c file is not on main yet)\r\n");
            continue;
        }
        int r = f();                     /* 7 and 8 never return */
        uart_puts(r == 0 ? "(test returned 0 = no failures)\r\n" : "(test returned failures)\r\n");
    }
}
