#ifndef NEURORV_H
#define NEURORV_H

#include <stdint.h>

/* DOT4: acc + sum of four signed int8 products */
static inline int32_t dot4(int32_t acc, uint32_t a, uint32_t b)
{
    __asm__ volatile (".insn r 0x0B, 0, 0, %0, %1, %2"
                      : "+r"(acc) : "r"(a), "r"(b));
    return acc;
}

static inline int32_t rqrelu(int32_t sum, int32_t mult)
{
    int32_t r;
    __asm__ volatile (".insn r 0x0B, 1, 0, %0, %1, %2"
                      : "=r"(r) : "r"(sum), "r"(mult));
    return r;
}

static inline int32_t relu(int32_t x)
{
    int32_t r;
    __asm__ volatile (".insn r 0x0B, 2, 0, %0, %1, x0"
                      : "=r"(r) : "r"(x));
    return r;
}

#define ARGMAX_INIT       0x80000000u
#define ARGMAX_INDEX(s)   ((s) & 0xFFFFu)

static inline uint32_t argmax_step(uint32_t state, int32_t value,
                                   uint32_t index)
{
    __asm__ volatile (".insn r 0x0B, 3, 0, %0, %1, %2"
                      : "+r"(state) : "r"(value), "r"(index));
    return state;
}

static inline void lp_setup(uint32_t count, uint32_t end_addr)
{
    __asm__ volatile (".insn r 0x2B, 0, 0, x0, %0, %1"
                      :: "r"(count), "r"(end_addr));
}

static inline uint32_t read_cycles(void)
{
    uint32_t c;
    __asm__ volatile ("rdcycle %0" : "=r"(c));
    return c;
}

static inline uint32_t read_instret(void)
{
    uint32_t c;
    __asm__ volatile ("rdinstret %0" : "=r"(c));
    return c;
}

static inline uint32_t read_dot4_count(void)
{
    uint32_t c;
    __asm__ volatile ("csrr %0, 0xC03" : "=r"(c));
    return c;
}

#endif
