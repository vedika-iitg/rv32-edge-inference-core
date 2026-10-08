"""
DOT4 Golden Reference Model - Architectural Decisions

1. Lane Order (Little-Endian Alignment):
   - Lane 0: bits [7:0]   (Byte 0 / LSB)
   - Lane 1: bits [15:8]  (Byte 1)
   - Lane 2: bits [23:16] (Byte 2)
   - Lane 3: bits [31:24] (Byte 3 / MSB)
   This directly aligns with a standard 'lw' (load word) instruction loading 
   four consecutive 8-bit signed integers from memory.

2. Accumulator Register (3-Register Operand Syntax):
   - Syntax: dot4 rd, rs1, rs2
   - Behavior: rd = rd + dot4(rs1, rs2)
   - The original value stored in 'rd' serves as the accumulator operand.
   - Requires a 3rd register file read port using the 'rd' address field.

3. Overflow & Underflow Strategy:
   - Modulo-2^32 Wrapping (Two's Complement).
   - Standard hardware adders wrap upon overflow/underflow at 32 bits.
   - Output wraps into the signed 32-bit range [-2,147,483,648 to 2,147,483,647].
"""

def unpack4(word: int) -> list[int]:
    """Extracts 4 signed 8-bit integers from a 32-bit unsigned word (Lane 0 = LSB)."""
    lanes = []
    for i in range(4):
        # Extract the 8-bit byte for lane i
        byte_val = (word >> (i * 8)) & 0xFF
        # Convert unsigned byte [0..255] to signed int8 [-128..127]
        if byte_val >= 128:
            byte_val -= 256
        lanes.append(byte_val)
    return lanes


def pack4(lanes: list[int]) -> int:
    """Packs 4 signed 8-bit integers [-128..127] into a 32-bit unsigned word."""
    word = 0
    for i, val in enumerate(lanes):
        # Convert signed int8 [-128..127] to unsigned byte [0..255]
        unsigned_byte = val & 0xFF
        # Shift into position and bitwise OR
        word |= unsigned_byte << (i * 8)
    return word


def wrap32(val: int) -> int:
    """Wraps any Python integer into a signed 32-bit range [-2^31 .. 2^31 - 1]."""
    # Wrap to 32 bits unsigned
    val_32 = val & 0xFFFFFFFF
    # Convert unsigned 32-bit to signed 32-bit (Two's Complement)
    if val_32 >= 0x80000000:
        val_32 -= 0x100000000
    return val_32

def dot4_ref(acc: int, a_word: int, b_word: int) -> int:
    """
    Computes the 4-lane dot product with accumulation:
        result = acc + (a0*b0 + a1*b1 + a2*b2 + a3*b3)
    where a_word and b_word each contain four signed 8-bit integers.
    The result wraps around to signed 32-bit (Two's Complement).
    """
    a_lanes = unpack4(a_word)
    b_lanes = unpack4(b_word)
    
    # Compute sum of 4 byte products
    lane_sum = sum(a * b for a, b in zip(a_lanes, b_lanes))
    
    # Add accumulator and wrap to signed 32-bit integer range
    return wrap32(acc + lane_sum)

# Each tuple is: (Case Description, acc, a_lanes, b_lanes, expected_value)
EDGE_CASES = [
    # 1. Largest positive product: (-128) * (-128) = 16384 per lane * 4 = 65536
    ("1. All lanes (-128) * (-128), acc = 0", 0, [-128, -128, -128, -128], [-128, -128, -128, -128], 65536),
    
    # 2. Largest negative product: (-128) * 127 = -16256 per lane * 4 = -65024
    ("2. All lanes (-128) * 127, acc = 0", 0, [-128, -128, -128, -128], [127, 127, 127, 127], -65024),
    
    # 3. Max positive without -128: 127 * 127 = 16129 per lane * 4 = 64516
    ("3. All lanes 127 * 127, acc = 0", 0, [127, 127, 127, 127], [127, 127, 127, 127], 64516),
    
    # 4. Zero inputs
    ("4. All zeros", 0, [0, 0, 0, 0], [0, 0, 0, 0], 0),
    
    # 5. Lane isolation: non-zero in Lane 3 only (30 * 40 = 1200)
    ("5. Only Lane 3 non-zero", 0, [0, 0, 0, 30], [0, 0, 0, 40], 1200),
    
    # 6. Signs cancel out: (10*10) + (-10*10) + (10*10) + (-10*10) = 0
    ("6. Mixed signs that cancel to 0", 0, [10, -10, 10, -10], [10, 10, 10, 10], 0),
    
    # 7. Distinct lane values (tests lane ordering): (1*5 + 2*6 + 3*7 + 4*8) = 70
    ("7. Distinct lanes [1,2,3,4] * [5,6,7,8]", 0, [1, 2, 3, 4], [5, 6, 7, 8], 70),
    
    # 8. Overflow wrapping: acc = 2^31 - 1 (2147483647), sum = 4 -> wraps to -2147483645
    ("8. Accumulator overflow wrapping", 2147483647, [1, 1, 1, 1], [1, 1, 1, 1], -2147483645),
    
    # 9. Negative acc with positive dot product: -100 + (10*5 * 4 = 200) = 100
    ("9. Negative accumulator with positive sum", -100, [10, 10, 10, 10], [5, 5, 5, 5], 100),
    
    # 10. Typical mixed values: acc = 100 + (2*3 + (-4)*5 + 6*(-7) + 8*9) = 100 + (6 - 20 - 42 + 72) = 116
    ("10. Typical mixed values with accumulator", 100, [2, -4, 6, 8], [3, 5, -7, 9], 116),
]

def run_edge_cases():
    """Runs all 10 edge cases and compares the reference model output against expected results."""
    print("=" * 60)
    print("RUNNING DOT4 GOLDEN REFERENCE EDGE CASES")
    print("=" * 60)
    
    passed = 0
    for name, acc, a_lanes, b_lanes, expected in EDGE_CASES:
        a_word = pack4(a_lanes)
        b_word = pack4(b_lanes)
        
        result = dot4_ref(acc, a_word, b_word)
        
        if result == expected:
            print(f"[PASS] {name}")
            passed += 1
        else:
            print(f"[FAIL] {name}")
            print(f"       Expected: {expected}, Got: {result}")
            
    print("-" * 60)
    print(f"Results: {passed}/{len(EDGE_CASES)} Edge Cases Passed")
    print("=" * 60)
    assert passed == len(EDGE_CASES), "Some edge cases failed!"


def run_random_fuzzing(num_tests=10000):
    """Fuzzes the reference model with random inputs to ensure robust bitwise math."""
    print(f"\nRunning {num_tests:,} Random Fuzzing Iterations...")
    for _ in range(num_tests):
        acc = random.randint(-2147483648, 2147483647)
        a_lanes = [random.randint(-128, 127) for _ in range(4)]
        b_lanes = [random.randint(-128, 127) for _ in range(4)]
        
        # Unpack/Pack Roundtrip check
        a_word = pack4(a_lanes)
        b_word = pack4(b_lanes)
        assert unpack4(a_word) == a_lanes
        assert unpack4(b_word) == b_lanes
        
        # Verify result stays within 32-bit signed range [-2^31, 2^31 - 1]
        res = dot4_ref(acc, a_word, b_word)
        assert -2147483648 <= res <= 2147483647
        
    print(f"Passed {num_tests:,} Fuzzing Tests Successfully!")

def export_test_vectors(filename="model/dot4_test_vectors.hex"):
    """Exports test vectors to a hex file for Verilog $readmemh loading."""
    with open(filename, "w") as f:
        for name, acc, a_lanes, b_lanes, expected in EDGE_CASES:
            a_word = pack4(a_lanes)
            b_word = pack4(b_lanes)
            # Format each 32-bit integer as an 8-digit hexadecimal string
            acc_hex = f"{acc & 0xFFFFFFFF:08x}"
            a_hex = f"{a_word & 0xFFFFFFFF:08x}"
            b_hex = f"{b_word & 0xFFFFFFFF:08x}"
            exp_hex = f"{expected & 0xFFFFFFFF:08x}"
            f.write(f"{acc_hex} {a_hex} {b_hex} {exp_hex}\n")
    print(f"Test vectors exported to '{filename}' successfully!")

if __name__ == "__main__":
    import random
    
    run_edge_cases()
    run_random_fuzzing(10000)
    export_test_vectors()
    print("\nAll tests and exports completed successfully! model/dot4_ref.py is complete.")