# Hardware loop unit: specification (frozen for Milestone 2)

Owner: Yukta. RTL: `rtl/hw_loop_unit.v`. Golden model: `tests/hwloop_ref.py`.
Instruction encoding: `docs/isa.md` section 3.

## Why it exists

In the course core a taken branch resolves in EX and costs a 2-cycle bubble. The DOT4
inner loop (`lw, lw, dot4, addi, addi, bne`) is 6 instructions plus 2 bubbles = 8 cycles
per 4 MACs. With the hardware loop the `bne`, and its bubbles, disappear:
5 cycles per 4 MACs, or 1.25 cycles per MAC (the abstract's design goal).

## Instruction

```
lp.setup rs1, rs2        # custom-1 (0x2B), funct3 000, rd = x0
    rs1 = N, the number of iterations
    rs2 = address of the LAST instruction of the loop body
```

The body is every instruction from `PC(lp.setup) + 4` up to and including `rs2`.

## Rules

| Case | Behaviour |
|---|---|
| N >= 2 | the body runs N times, then execution continues at `rs2 + 4` |
| N = 1 | the body runs once; no jump is ever taken |
| N = 0 | treated like N = 1 (the body is straight-line code and has already been fetched). Software must not rely on N = 0 skipping the body |
| Nesting | **one level only.** A second `lp.setup` inside an active loop replaces the first. (The abstract says "nested loops"; update it to "one level" or add a second set of registers as a Goal item.) |
| Branch or jump inside the body | allowed only if it does not leave the body. A taken branch in EX has priority over the loop jump in the same cycle |
| Branch out of the body | not allowed while the loop is active (the unit would still be armed) |
| Stalls | the counter only moves when fetch actually advances (`fetch_advance`) |
| Minimum body | **at least 3 instructions.** When lp.setup executes, fetch is already 2 instructions ahead, so a shorter body is fetched past its end before the unit is armed (found in the week-1 timing simulation) |
| Interrupts / exceptions | none in this core |

## How the unit decides (one cycle)

```
at_end    = active && fetch_pc == end
loop_jump = at_end && count > 1         -> next PC = start
on at_end:  count > 1 ? count-- : active = 0
```

## Example in C (from `sw/tests/insn_check.c`)

```c
__asm__ volatile (
    "lui   t0, %%hi(1f)\n\t"
    "addi  t0, t0, %%lo(1f)\n\t"
    ".insn r 0x2B, 0, 0, x0, %[n], t0\n\t"   /* lp.setup n, end=1f */
    "addi  %[i], %[i], 1\n\t"
    "add   %[s], %[s], %[i]\n\t"
    "1: addi %[k], %[k], 2\n\t"              /* last body instruction */
    : ...);
```

Note `lui` + `addi` instead of `la`: `la` becomes AUIPC, which the course core does not have.

## Tests the Milestone 3 testbench must include

N = 0, 1, 2 and a large N; a 3-instruction body (the minimum); a stall in the middle of the body;
a taken branch on the same cycle as the loop jump; re-arming a second loop after the first ends.

## Verified (week 2, tb/tb_hw_loop.v)

| Case | Result |
|---|---|
| N = 0, 1, 2, 5, 100, 3-instruction body | executes exactly max(N,1) bodies, no extra instructions |
| 4-instruction body, 30% random stall cycles | correct (count moves only when fetch advances) |
| N = 50 with 60% stall cycles | correct |
| taken branch inside the body on the same cycle as the loop jump | branch wins, count not decremented by the squashed fetch |
| second lp.setup after the first loop ends | re-arms correctly |

The draft body (11 Oct) fails 4 of these 9 cases: both stall cases, the branch case and the re-arm case.

## In the core (week 3, rtl/core/pipeline.v + sw/tests/hwloop_test.c)

| Case | Result |
|---|---|
| N = 10, 1, 0 (runs once), 1000; 3-instruction body | correct sums and counts |
| taken branch inside the body to the last body instruction | branch wins, 10 iterations |
| second loop right after the first | re-arms |
| lw, lw, addi, addi, dot4 body over 16 words | same sum as the C loop |
| 100 iterations of a 3-instruction body | 302 cycles (3 per iteration + lp.setup + the rdcycle) |
| the same body closed with addi + bne | 599 cycles (4 instructions + 2 flushed per taken bne) |

matvec 16x64: 2,170 cycles with dot4 in a bne loop, 1,468 with the hardware loop.
Count 0 is treated as 1 (the body is already being fetched when lp.setup executes).


