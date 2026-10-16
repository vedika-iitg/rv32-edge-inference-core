/*
 * neurorv.h - C helpers for the NeuroRV custom instructions.
 * Encodings are defined in docs/isa.md; change both files together.
 *
 * Every macro uses GNU ".insn r opcode, funct3, funct7, rd, rs1, rs2",
 * so a stock RISC-V GCC (binutils >= 2.30) can emit our instructions.
 */
#ifndef NEURORV_H
#define NEURORV_H

#include <stdint.h>

/* custom-0 = 0x0B, custom-1 = 0x2B */

/* acc = acc + sum of 4 signed int8 products (lane 0 = bits 7:0) */
static inline int32_t dot4(int32_t acc, uint32_t a, uint32_t b)
{
    /* "+r": acc is both read (third read port) and written */
    __asm__ volatile (".insn r 0x0B, 0, 0, %0, %1, %2"
                      : "+r"(acc) : "r"(a), "r"(b));
    return acc;
}

/* clamp((sum * mult) >> 24, 0, 127) */
static inline int32_t rqrelu(int32_t sum, int32_t mult)
{
    int32_t r;
    __asm__ volatile (".insn r 0x0B, 1, 0, %0, %1, %2"
                      : "=r"(r) : "r"(sum), "r"(mult));
    return r;
}

/* x < 0 ? 0 : x */
static inline int32_t relu(int32_t x)
{
    int32_t r;
    __asm__ volatile (".insn r 0x0B, 2, 0, %0, %1, x0"
                      : "=r"(r) : "r"(x));
    return r;
}

/* Running arg-max. state = {max_val[15:0], max_idx[15:0]}.
 * Start with ARGMAX_INIT; read the answer with ARGMAX_INDEX(state). */
#define ARGMAX_INIT       0x80000000u
#define ARGMAX_INDEX(s)   ((s) & 0xFFFFu)
static inline uint32_t argmax_step(uint32_t state, int32_t value, uint32_t index)
{
    __asm__ volatile (".insn r 0x0B, 3, 0, %0, %1, %2"
                      : "+r"(state) : "r"(value), "r"(index));
    return state;
}

/* Hardware loop: the instructions after this one, up to and including
 * the instruction at end_addr, run `count` times. See docs/hwloop_spec.md.
 * In practice use it from assembly with a label for end_addr. */
static inline void lp_setup(uint32_t count, uint32_t end_addr)
{
    __asm__ volatile (".insn r 0x2B, 0, 0, x0, %0, %1"
                      :: "r"(count), "r"(end_addr));
}

/* Performance counters (docs/isa.md section 4) */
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

#endif /* NEURORV_H */
