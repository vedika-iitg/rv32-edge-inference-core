# Timing diagrams (Milestone 2)

Both figures come from an **RTL simulation** (Icarus Verilog) of the course 3-stage core, with
the NeuroRV additions, running the real inner loop of one MNIST hidden neuron for 2 iterations.
Every value in them is read from the simulation trace; the drawing scripts also check that the
stage lanes agree with the stall and flush signals. Same data in both runs, same answer:
a3 = 31707 (accumulator), a4 = 17 (= (31707 x 9252) >> 24), byte 0x11 stored at 0x300.

| Figure | What it shows | Owner / commit |
|---|---|---|
| `dot4_loop_waveform.png` (+ `.pdf`, `.svg`, `_portrait.png`) | The loop with `bne`: 9 instructions + 2 flushed slots = **11 cycles per 8 MACs**. DOT4 one EX cycle; load-use bypass into DOT4 (C7, C18); accumulator bypass on read port 3 (C8, C19); taken branch flushes 2 slots (C12-C13); 2-cycle RQRELU stall (C23). This is Figure 2 of the block diagram report | **Vedika, V6** |
| `dot4_loop_stages.png` | Same run as an instruction x cycle stage chart | Vedika, V6 |
| `hwloop_waveform.png` (+ `.pdf`, `.svg`, `_portrait.png`) | The same loop with `lp.setup` instead of `bne`: **8 cycles per 8 MACs**, no branch, no flush. lp.setup in EX (C5) arms the unit; fetch at the end PC 0x48 redirects to 0x2C (C11 -> C12); on the last pass fetch falls through (C19) | **Yukta, Y6** |

Over a full hidden neuron (98 iterations) that is 1,078 vs 784 cycles in the loop, **27% fewer**
(arithmetic from the two measured iteration lengths, not a full-layer simulation).

## What goes into each commit

**Vedika (V6)** copies into the repo's `docs/timing/`:
`dot4_loop_waveform.*`, `dot4_loop_stages.png`, this `README.md`, and the folder `source/`
(reference RTL, `hidden_neuron.S`, hex files, drawing scripts).
Commit message: `docs: DOT4 inner-loop timing diagram from RTL simulation`

**Yukta (Y6)**, after Vedika's commit, copies:
`hwloop_waveform.*`, and the files in `source_hwloop/` **into `source/`** (same sub-folders;
`IF_ID.v`, `pipeline.v`, `opcode.vh`, `tb_trace.v` are replaced, the rest are new).
Commit message: `docs: hardware-loop timing diagram from RTL simulation`

Her change to the reference RTL is small and is all marked `[NeuroRV-HWLOOP]`: decode of
custom-1 (0x2B) into an `lpsetup` bit in ID/EX, the loop unit, and one extra case in the PC mux
(`loop_jump ? loop_target`). Her real `rtl/hw_loop_unit.v` should behave like
`source_hwloop/rtl/hw_loop_unit.v`, which is the kit module with its Milestone 3 TODOs filled
(count only when fetch advances; a taken branch in EX wins).

## Captions (paste under the figures)

> **DOT4 loop.** 26 cycles of the hidden-layer inner loop (2x unrolled: 4 loads, 2 `dot4`,
> 2 pointer `addi`, `bne`) for the last two iterations, then `rqrelu` and the store. Registers are
> read in EX with a WB-to-EX bypass; loads and DOT4 need no stall; the taken `bne` flushes two
> wrong-path instructions; RQRELU takes two EX cycles and stalls the front end for one.

> **Hardware loop.** The same loop and data with `lp.setup a2, t5` (count 2, end 0x48) instead of
> `bne`. When fetch reaches the last body instruction with count > 1, the loop unit redirects fetch
> to the first body instruction in the same cycle, so no branch executes and nothing is flushed:
> 8 cycles per iteration instead of 11.

## Regenerate

Vedika's version (from `source/sw/`):

```
iverilog -g2005 -I ../rtl -o sim ../rtl/tb_trace.v ../rtl/pipeline.v ../rtl/memory.v ../rtl/dot4_unit.v
vvp -n sim | grep -E '^(cyc|[0-9])' > trace.csv
python3 draw_waveform.py trace.csv      # pip install matplotlib pillow
```

After Yukta's commit, both from `source/sw/`: `sh run_timing.sh branch` and `sh run_timing.sh hwloop`.

## Read before the viva

- `source/` is a **reference model** made to draw these figures (course core with its TODOs
  filled in), not the team's RTL. Compare your own modules' waveforms with it.
- RQRELU is drawn as a **2-cycle** unit; the group has not confirmed this yet. If it becomes
  single-cycle, C23 (and C22-C23 in the hardware-loop figure) lose the stall.
- Hardware-loop rule found in this simulation: when lp.setup is in EX, fetch is already 2
  instructions ahead, so the loop body must be **at least 3 instructions** (now in `docs/hwloop_spec.md`).
- Timing at 100 MHz (load -> bypass -> DOT4) is not checked by any of this; only Vivado can.
