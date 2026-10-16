# DOT4 Third Register-File Read Port

## Purpose

The custom `dot4` instruction computes a four-lane signed 8-bit dot product and adds the result to a 32-bit accumulator:

result = acc + sum(a[i] * b[i], i = 0..3) modulo 2^32

The accumulator is the old value of the destination register (`rd`). Therefore, the instruction needs the values of `rs1`, `rs2`, and the old `rd` during execution.

## Register-file read values

- **Read port 1:** supplies operand `a` from `rs1`.
- **Read port 2:** supplies operand `b` from `rs2`.
- **Read port 3:** supplies the accumulator `acc` from the old value of `rd`.

The third value allows the execution unit to calculate the accumulated dot product without requiring a separate accumulator-read instruction.

## DOT4 execution unit

The combinational module `rtl/dot4_unit.v` accepts three 32-bit inputs (`a`, `b`, and `acc`) and produces the 32-bit `result`.

Each operand contains four signed 8-bit lanes. The module multiplies corresponding lanes, sign-extends the products, and adds them to `acc`. The 32-bit result wraps modulo 2^32.

The module is combinational and does not introduce an internal multi-cycle operation or stall.

## Verification

The testbench `tb/tb_dot4.v` checks the result against the reference vectors in `tests/vectors/dot4_vectors.hex`.

The vector set contains 10 edge cases and 10,000 deterministic random cases. A successful simulation reports:

`PASS: 10010 DOT4 cases`

The testbench should be run from the repository root so the relative vector-file path resolves correctly.

## Integration note

The execution unit's `acc` input must be connected to the old destination-register value supplied by the register-file read path. The surrounding processor integration must ensure that this value is available during DOT4 execution and that the instruction's destination writeback uses the computed result.
