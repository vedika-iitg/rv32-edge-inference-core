# Same hidden-neuron inner loop as hidden_neuron.S, but with the hardware loop:
# lp.setup replaces the loop-closing bne, so there is no branch and no flush.
#   acc = bias + sum_k dot4(x[k], w[k])   ;   h = rqrelu(acc, M = 9252)
# 2 iterations (16 input bytes) so the trace fits on one page; the real layer
# runs 98 iterations per neuron. Data in DMEM: x at 0x100, w at 0x200, h at 0x300.
    .section .text
    .option norelax             # keep lui+addi exactly as written
    .globl _start
_start:
    nop                         # first fetch after reset is a NOP
    addi  a0, x0, 0x100         # a0 = &x
    addi  a1, x0, 0x200         # a1 = &w
    addi  a2, x0, 2             # a2 = iteration count
    addi  a3, x0, 1500          # a3 = acc = bias
    lui   t3, 2                 # t3 = 8192
    addi  t3, t3, 1060          #    + 1060 = 9252 (requant multiplier M)
    addi  a5, x0, 0x300         # a5 = &h (output)
    lui   t5, %hi(body_end)     # t5 = address of the last body instruction
    addi  t5, t5, %lo(body_end) #      (lui+addi: the core has no AUIPC)
    .insn r 0x2B, 0, 0, x0, a2, t5   # lp.setup a2, t5
loop:
    lw    t0, 0(a0)             # x[0..3]
    lw    t1, 0(a1)             # w[0..3]
    lw    t2, 4(a0)             # x[4..7]
    lw    t4, 4(a1)             # w[4..7]
    .insn r 0x0B, 0, 0, a3, t2, t4   # dot4 a3, t2, t4
    .insn r 0x0B, 0, 0, a3, t0, t1   # dot4 a3, t0, t1
    addi  a0, a0, 8
body_end:
    addi  a1, a1, 8             # last body instruction: fetch jumps back to loop
    .insn r 0x0B, 1, 0, a4, a3, t3   # rqrelu a4, a3, t3
    sb    a4, 0(a5)             # h[0] = a4
    addi  a5, a5, 1
done:
    j     done
    nop                         # padding: wrong-path fetches after j are legal
    nop
