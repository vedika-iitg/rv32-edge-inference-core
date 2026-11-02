# conv_fast_asm.S - the "loop" engine of conv_fast.c: the 3x3 layer with the
# hardware loop, dot4 and rqrelu (week 4, Vidhathri). conv_fast.c calls it
# twice: once on the image (outputs c = 4q and 4q+1) and once on the copy
# shifted by 2 pixels (outputs c = 4q+2 and 4q+3).
#
# conv_pairs(a0 = the image or the shifted copy (rows are 28 bytes apart),
#            a1 = &out[0] or &out[2] (output rows are 26 bytes apart),
#            a2 = kw: 6 words, the 3 kernel rows for lanes 0-2, then the
#                 same 3 rows moved to lanes 1-3,
#            a3 = output pairs per row: 7 on the image, 6 on the copy)
#
# For each of the 26 output rows the hardware loop runs a3 times. Pass q reads
# word q of rows r, r+1, r+2 (pixels 4q..4q+3 of each, or 4q+2..4q+5 in the
# copy) and computes TWO outputs from the same three words:
#   left  = dot4 with the kernel in lanes 0-2 (pixels 4q, 4q+1, 4q+2)
#   right = dot4 with the kernel in lanes 1-3 (pixels 4q+1, 4q+2, 4q+3)
#   out   = rqrelu(acc << 4, 16384) = clamp(acc >> 6, 0, 127)   (see conv.h)
# The loop body is 19 instructions with no branch. Only the row loop uses bne,
# because the hardware loop is one level only (docs/hwloop_spec.md).
# s0-s3 hold the moved kernel, so they are saved on the stack (calling
# convention: s registers belong to the caller).
    .text
    .globl conv_pairs
conv_pairs:
    addi  sp, sp, -16
    sw    s0, 0(sp)
    sw    s1, 4(sp)
    sw    s2, 8(sp)
    sw    s3, 12(sp)
    lw    t3, 0(a2)             # kernel row 0, lanes 0-2
    lw    t4, 4(a2)             # kernel row 1, lanes 0-2
    lw    t5, 8(a2)             # kernel row 2, lanes 0-2
    lw    s1, 12(a2)            # kernel row 0, lanes 1-3
    lw    s2, 16(a2)            # kernel row 1, lanes 1-3
    lw    s3, 20(a2)            # kernel row 2, lanes 1-3
    lui   t6, 4                 # M = 0x4000 = 16384
    li    a7, 26                # output rows left
    lui   a6, %hi(cp_end)
    addi  a6, a6, %lo(cp_end)
cp_row:
    mv    a4, a0                # word q of row r
    mv    a5, a1                # output (r, 4q + s)
    .insn r 0x2B, 0, 0, x0, a3, a6   # lp.setup a3, cp_end
    lw    t0, 0(a4)             # row r
    lw    t1, 28(a4)            # row r+1
    lw    t2, 56(a4)            # row r+2
    addi  a4, a4, 4
    li    a2, 0                 # left acc
    li    s0, 0                 # right acc
    .insn r 0x0B, 0, 0, a2, t0, t3   # dot4 a2, t0, t3
    .insn r 0x0B, 0, 0, s0, t0, s1   # dot4 s0, t0, s1
    .insn r 0x0B, 0, 0, a2, t1, t4   # dot4 a2, t1, t4
    .insn r 0x0B, 0, 0, s0, t1, s2   # dot4 s0, t1, s2
    .insn r 0x0B, 0, 0, a2, t2, t5   # dot4 a2, t2, t5
    .insn r 0x0B, 0, 0, s0, t2, s3   # dot4 s0, t2, s3
    slli  a2, a2, 4
    slli  s0, s0, 4
    .insn r 0x0B, 1, 0, a2, a2, t6   # rqrelu a2, a2, t6
    .insn r 0x0B, 1, 0, s0, s0, t6   # rqrelu s0, s0, t6
    sb    a2, 0(a5)
    sb    s0, 1(a5)
cp_end:
    addi  a5, a5, 4             # next pair: c + 4
    addi  a0, a0, 28            # next row
    addi  a1, a1, 26            # next output row
    addi  a7, a7, -1
    bne   a7, x0, cp_row
    lw    s0, 0(sp)
    lw    s1, 4(sp)
    lw    s2, 8(sp)
    lw    s3, 12(sp)
    addi  sp, sp, 16
    ret
