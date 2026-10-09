
import numpy as np


def requant_relu(acc, M=9252, S=24):
    """
    Golden reference for hidden-layer requantisation + ReLU.

    acc: signed accumulator value
    M: fixed-point multiplier
    S: right-shift amount

    Returns a value in [0, 127].
    """
    scaled = (int(acc) * int(M)) >> int(S)
    return max(0, min(127, scaled))


def argmax10(scores):
    """
    Return the index of the largest of 10 output scores.
    Ties select the first index, matching NumPy argmax.
    """
    scores = np.asarray(scores)

    if scores.shape != (10,):
        raise ValueError("Expected exactly 10 output scores")

    return int(np.argmax(scores))


def run_tests():
    print("=== Requantise + ReLU tests ===")

    cases = [
        (0, 0),
        (-1000, 0),
        (100, 0),
        (200, 0),
        (100000, 55),
    ]

    for acc, expected in cases:
        result = requant_relu(acc)
        assert result == expected, (
            f"acc={acc}: expected {expected}, got {result}"
        )
        print(f"PASS: acc={acc}, output={result}")

    # Boundary and saturation checks.
    assert requant_relu(2**31 - 1) == 127
    assert requant_relu(-(2**31)) == 0
    assert 0 <= requant_relu(123456) <= 127

    print("PASS: accumulator boundaries and saturation")

    print("\n=== ARGMAX tests ===")

    assert argmax10([0, 1, 2, 9, 3, 4, 5, 6, 7, 8]) == 3
    assert argmax10([-10, -9, -8, -7, -6, -5, -4, -3, -2, -1]) == 9
    assert argmax10([5, 5, 1, 0, 0, 0, 0, 0, 0, 0]) == 0

    print("PASS: largest score selected")
    print("PASS: negative scores handled")
    print("PASS: ties select first index")

    print("\nAll M5 golden-reference tests passed.")

    
def run_random_tests(num_tests=10000):
    """Stress-test requantisation and ReLU with random int32 accumulators."""
    rng = np.random.default_rng(42)

    for acc in rng.integers(
        -(2**31), 2**31, size=num_tests, dtype=np.int64
    ):
        acc = int(acc)

        # Independent integer reference expression.
        expected = (acc * 9252) // (2**24)
        expected = max(0, min(127, expected))

        actual = requant_relu(acc)

        assert actual == expected, (
            f"Mismatch: acc={acc}, expected={expected}, actual={actual}"
        )
        assert 0 <= actual <= 127

    print(f"PASS: {num_tests:,} random requantisation tests")





if __name__ == "__main__":
    run_tests()
    
if __name__ == "__main__":
    run_tests()
    run_random_tests()