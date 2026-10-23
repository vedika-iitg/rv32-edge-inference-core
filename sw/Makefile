# Build a C program into imem.hex / dmem.hex for the NeuroRV core.
#
#   make hello            -> build/hello/{hello.elf, hello.dis, imem.hex, dmem.hex}
#   make insn_check       -> same for tests/insn_check.c
#   make CROSS=riscv-none-elf- hello     (xPack toolchain on Windows)
#   make PYTHON=python hello             (if python3 is called python)
#
# Programs live in tests/<name>.c. Copy build/<name>/imem.hex and dmem.hex
# next to the testbench (or into the Vivado project) before simulating.

CROSS   ?= riscv64-unknown-elf-
CC      := $(CROSS)gcc
OBJCOPY := $(CROSS)objcopy
OBJDUMP := $(CROSS)objdump
PYTHON  ?= python3

# older toolchains (gcc < 12, e.g. riscv-none-embed-) do not know _zicsr: make MARCH=rv32i
MARCH   ?= rv32i_zicsr
CFLAGS  := -march=$(MARCH) -mabi=ilp32 -O2 -ffreestanding -fno-builtin \
           -nostdlib -nostartfiles -Iinclude -Wall
# rv32i has no multiply instruction: gcc calls __mulsi3 etc. from libgcc
LIBGCC  := $(shell $(CC) -march=rv32i -mabi=ilp32 -print-libgcc-file-name)
LDFLAGS  = -T link.ld -Wl,--no-check-sections

IMEM_WORDS := 4096
DMEM_WORDS := 16384

BUILD := build

# no default target: name the program, e.g. make hello
all:
	@echo "usage: make <program>   (tests/<program>.c)"

# week 3: `make menu` = every board test in one image (tests/menu.c), so the
# board needs one bitstream instead of one per program. Each test is compiled
# with -Dmain=<name>_main and linked next to menu.c. Tests not committed yet
# are left out (menu.c says "not in this build" for them).
MENU_ALL := counters_test dot4_test hwloop_test nn_ops_test \
            matvec_dot4 fir_fast image_echo mnist
MENU := $(foreach p,$(MENU_ALL),$(if $(wildcard tests/$(p).c),$(p)))

menu: tests/menu.c $(MENU:%=tests/%.c) crt0.S link.ld $(wildcard include/*.h)
	mkdir -p $(BUILD)/$@
	for p in $(MENU); do \
	  $(CC) $(CFLAGS) -Dmain=$${p}_main -c tests/$$p.c -o $(BUILD)/$@/$$p.o || exit 1; done
	$(CC) $(CFLAGS) $(LDFLAGS) -Wl,-Map=$(BUILD)/$@/$@.map crt0.S tests/menu.c \
	    $(MENU:%=$(BUILD)/$@/%.o) $(LIBGCC) -o $(BUILD)/$@/$@.elf
	$(OBJDUMP) -d -M no-aliases $(BUILD)/$@/$@.elf > $(BUILD)/$@/$@.dis
	@if grep -q 'auipc' $(BUILD)/$@/$@.dis; then \
	  echo "ERROR: $@ uses AUIPC, which the core does not implement"; exit 1; fi
	$(OBJCOPY) -O binary -j .text $(BUILD)/$@/$@.elf $(BUILD)/$@/imem.bin
	$(OBJCOPY) -O binary -j .rodata -j .data $(BUILD)/$@/$@.elf $(BUILD)/$@/dmem.bin
	$(PYTHON) bin2hex.py $(BUILD)/$@/imem.bin $(BUILD)/$@/imem.hex $(IMEM_WORDS)
	$(PYTHON) bin2hex.py $(BUILD)/$@/dmem.bin $(BUILD)/$@/dmem.hex $(DMEM_WORDS)

# mini demo: a program may have an assembly part, tests/<program>_asm.S,
# which is linked in when it exists (mnist_demo uses it for the hardware loop)
%: tests/%.c crt0.S link.ld $(wildcard include/*.h) $(wildcard tests/*_asm.S)
	mkdir -p $(BUILD)/$@
	$(CC) $(CFLAGS) $(LDFLAGS) -Wl,-Map=$(BUILD)/$@/$@.map crt0.S $< $(wildcard tests/$@_asm.S) $(LIBGCC) -o $(BUILD)/$@/$@.elf
	$(OBJDUMP) -d -M no-aliases $(BUILD)/$@/$@.elf > $(BUILD)/$@/$@.dis
	@# the course core has no AUIPC: refuse to produce hex that uses it
	@if grep -q 'auipc' $(BUILD)/$@/$@.dis; then \
	  echo "ERROR: $@ uses AUIPC, which the core does not implement"; exit 1; fi
	$(OBJCOPY) -O binary -j .text $(BUILD)/$@/$@.elf $(BUILD)/$@/imem.bin
	$(OBJCOPY) -O binary -j .rodata -j .data $(BUILD)/$@/$@.elf $(BUILD)/$@/dmem.bin
	$(PYTHON) bin2hex.py $(BUILD)/$@/imem.bin $(BUILD)/$@/imem.hex $(IMEM_WORDS)
	$(PYTHON) bin2hex.py $(BUILD)/$@/dmem.bin $(BUILD)/$@/dmem.hex $(DMEM_WORDS)

clean:
	rm -rf $(BUILD)

.PHONY: all clean menu
