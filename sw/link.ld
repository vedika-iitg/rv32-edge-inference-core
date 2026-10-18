/*
 * link.ld - NeuroRV memory layout (see docs/memory_map.md).
 *
 * Harvard memories: IMEM and DMEM are separate BRAMs and BOTH start at
 * address 0. Instruction fetch only sees IMEM; loads and stores only see
 * DMEM. So everything the program READS as data (.rodata strings, weight
 * tables, .data) must live in DMEM, not next to the code.
 */
OUTPUT_ARCH("riscv")
ENTRY(_start)

IMEM_SIZE = 16K;   /* 4096 x 32-bit words */
DMEM_SIZE = 64K;   /* 16384 x 32-bit words, data addresses 0x0000_0000-0x0000_FFFF */

MEMORY
{
    IMEM (rx)  : ORIGIN = 0x00000000, LENGTH = 16K
    DMEM (rw)  : ORIGIN = 0x00000000, LENGTH = 64K
}

SECTIONS
{
    .text : {
        KEEP(*(.text.init))          /* crt0 must be at PC 0 (reset PC) */
        *(.text .text.*)
    } > IMEM

    .rodata : {
        *(.rodata .rodata.* .srodata .srodata.*)
    } > DMEM

    .data : {
        *(.data .data.* .sdata .sdata.*)
        __global_pointer$ = . + 0x800;
    } > DMEM

    /* week 2 fix: crt0 clears .bss with sw, one WORD at a time, so .bss
       must start on a 4-byte boundary. Without this ALIGN, memtest's .bss
       started at 0x5B and the first sw (to the word at 0x58) wiped the
       last bytes of .rodata, i.e. the "\r\n" string. */
    .bss (NOLOAD) : ALIGN(4) {
        . = ALIGN(4);
        __bss_start = .;
        *(.sbss .sbss.* .bss .bss.* COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > DMEM

    __stack_top = ORIGIN(DMEM) + LENGTH(DMEM);   /* stack grows down from 0x10000 */

    /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.note*) *(.eh_frame*) }
}
