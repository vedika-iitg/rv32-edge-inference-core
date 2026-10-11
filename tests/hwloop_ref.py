#!/usr/bin/env python3
"""hwloop_ref.py - golden model of the hardware loop (docs/hwloop_spec.md).

trace(setup_pc, count, end_pc, after) returns the sequence of PCs the core
must EXECUTE, starting with the lp.setup itself and stopping `after`
instructions past the loop. A body with no branches is assumed.

Run it to check the rules for count 0, 1, 2 and 5, and to print a trace
you can compare with the simulation waveform.
"""


def trace(setup_pc, count, end_pc, after=2):
    start = setup_pc + 4
    assert end_pc >= start and (end_pc - start) % 4 == 0, "end must be a body instruction"
    pcs = [setup_pc]
    runs = max(count, 1)                     # count 0 behaves like 1 (docs/hwloop_spec.md)
    for _ in range(runs):
        pcs += list(range(start, end_pc + 4, 4))
    pcs += [end_pc + 4 * (i + 1) for i in range(after)]
    return pcs


def body_runs(pcs, start, end_pc):
    return sum(1 for pc in pcs if pc == end_pc)


def main():
    setup, end = 0x100, 0x10C                # body = 0x104, 0x108, 0x10C (3 instructions)
    for n, want in [(0, 1), (1, 1), (2, 2), (5, 5)]:
        pcs = trace(setup, n, end)
        got = body_runs(pcs, setup + 4, end)
        assert got == want, f"count {n}: body ran {got} times, expected {want}"
        print(f"count {n}: body runs {got}x  PCs: " + " ".join(f"{p:x}" for p in pcs))
    # executed instructions = 1 setup + N * body length: no branch, no bubble
    assert len(trace(setup, 5, end, after=0)) == 1 + 5 * 3
    print("all hardware-loop reference checks pass")


if __name__ == "__main__":
    main()
