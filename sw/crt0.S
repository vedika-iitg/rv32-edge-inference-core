
/*
 * crt0.S - startup code. Runs at PC 0 after reset.
 * Set gp and sp, clear .bss, call main, then halt.
 * Use lui + addi because the core does not implement AUIPC.
 */
    .section .text.init, "ax"
    .globl _start
_start:
    .option push
    .option norelax
    lui  gp, %hi(__global_pointer$)
    addi gp, gp, %lo(__global_pointer$)
    .option pop

    lui  sp, %hi(__stack_top)
    addi sp, sp, %lo(__stack_top)

    lui  t0, %hi(__bss_start)
    addi t0, t0, %lo(__bss_start)
    lui  t1, %hi(__bss_end)
    addi t1, t1, %lo(__bss_end)

1:  bgeu t0, t1, 2f
    sw   zero, 0(t0)
    addi t0, t0, 4
    j    1b
2:
    call main

    /* No operating system to return to. */
3:  j    3b
