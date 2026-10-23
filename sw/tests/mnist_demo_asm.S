# mnist_demo_asm.S - layer 1 (784 -> 32) of the MNIST network for the demo,
# with the hardware loop. Linked into mnist_demo (sw/Makefile picks up
# tests/<program>_asm.S by itself). Mini demo, Yukta.
#
# Both functions use only argument and temporary registers (a0-a7, t0-t6),
# so they need no stack frame. The end address of the loop body is built
# with lui + addi, never la: la becomes AUIPC, which our core does not have.
# Loop rules (docs/hwloop_spec.md): one level, body at least 3 instructions,
# a count of 0 runs the body once, so the caller never passes 0.

    .section .text
    .option norelax

# ---------------------------------------------------------------------------
# layer1_hwloop(a0 = x, a1 = W1, a2 = B1, a3 = h)
#   x  = 196 words, 4 pixels each      W1 = 32 rows of 196 words
#   h  = 32 bytes out: rqrelu(B1[j] + sum x*W1[j])
# Inner loop: 2 words = 8 MACs per iteration, 98 iterations per neuron.
# Body = 8 instructions, no branch, so no flushed cycles.
    .globl layer1_hwloop
layer1_hwloop:
    mv    a6, a0                # a6 = &x (each neuron starts here again)
    mv    a5, a3                # a5 = &h
    lui   t3, 2
    addi  t3, t3, 1060          # t3 = 9252 = M_REQ (rqrelu multiplier)
    li    t5, 32                # neurons left
    lui   a7, %hi(hw_end)       # a7 = address of the last body instruction
    addi  a7, a7, %lo(hw_end)
    li    t6, 98                # iterations per neuron
hw_neuron:
    mv    a0, a6
    lw    a3, 0(a2)             # acc = bias
    addi  a2, a2, 4
    .insn r 0x2B, 0, 0, x0, t6, a7   # lp.setup t6, a7
    lw    t0, 0(a0)
    lw    t1, 0(a1)
    lw    t2, 4(a0)
    lw    t4, 4(a1)
    .insn r 0x0B, 0, 0, a3, t2, t4   # dot4 a3, t2, t4
    .insn r 0x0B, 0, 0, a3, t0, t1   # dot4 a3, t0, t1
    addi  a0, a0, 8
hw_end:
    addi  a1, a1, 8
    .insn r 0x0B, 1, 0, a4, a3, t3   # rqrelu a4, a3, t3
    sb    a4, 0(a5)
    addi  a5, a5, 1
    addi  t5, t5, -1
    bne   t5, x0, hw_neuron
    ret

# ---------------------------------------------------------------------------
# layer1_sparse(a0 = list, a1 = n, a2 = W1, a3 = B1, a4 = h)
#   list = n pairs {x word, byte offset of that word in a W1 row}, only the
#          words of the image that are not all zero (n >= 1, see the caller)
# Zero-skip: a word of four 0 pixels adds nothing, so each neuron loops over
# the list instead of all 196 words. A typical digit has about 50 non-zero
# words, so layer 1 does about a quarter of the work.
    .globl layer1_sparse
layer1_sparse:
    mv    a6, a0                # list start
    mv    t6, a1                # iterations = non-zero words
    mv    a1, a2                # a1 = W1 row of the current neuron
    mv    a2, a3                # a2 = &bias
    mv    a5, a4                # a5 = &h
    lui   t3, 2
    addi  t3, t3, 1060          # M_REQ = 9252
    li    t5, 32
    lui   a7, %hi(sp_end)
    addi  a7, a7, %lo(sp_end)
sp_neuron:
    mv    a0, a6
    lw    a3, 0(a2)             # acc = bias
    addi  a2, a2, 4
    .insn r 0x2B, 0, 0, x0, t6, a7   # lp.setup t6, a7
    lw    t0, 0(a0)             # x word
    lw    t1, 4(a0)             # its byte offset in the row
    add   t2, a1, t1
    lw    t4, 0(t2)             # the matching weight word
    addi  a0, a0, 8
sp_end:
    .insn r 0x0B, 0, 0, a3, t0, t4   # dot4 a3, t0, t4
    .insn r 0x0B, 1, 0, a4, a3, t3   # rqrelu a4, a3, t3
    sb    a4, 0(a5)
    addi  a5, a5, 1
    addi  a1, a1, 784           # next neuron's W1 row (196 words)
    addi  t5, t5, -1
    bne   t5, x0, sp_neuron
    ret
