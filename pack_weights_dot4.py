
import numpy as np
from pathlib import Path

# Load the trained quantized model.
q = np.load("weights_int8.npz")
out_dir = Path("exported_weights")
out_dir.mkdir(exist_ok=True)


def pack4(lanes):
    """Pack four signed int8 values; lane 0 occupies the lowest byte."""
    if len(lanes) != 4:
        raise ValueError("Exactly four lanes are required")

    word = 0
    for i, value in enumerate(lanes):
        value = int(value)
        if not -128 <= value <= 127:
            raise ValueError(f"Value {value} does not fit in int8")
        word |= (value & 0xFF) << (8 * i)

    return word


def unpack4(word):
    """Unpack a 32-bit word into four signed int8 values."""
    lanes = []
    for i in range(4):
        value = (word >> (8 * i)) & 0xFF
        if value >= 128:
            value -= 256
        lanes.append(value)
    return lanes


def export_matrix(filename, weights):
    """
    Each row represents one output neuron's weights.
    Pack each row in groups of four consecutive input weights.
    """
    weights = np.asarray(weights)
    if weights.ndim != 2:
        raise ValueError("Expected a 2D weight matrix")

    output_neurons, input_neurons = weights.shape

    if input_neurons % 4 != 0:
        raise ValueError(
            f"Input dimension {input_neurons} is not divisible by 4"
        )

    words = []
    for neuron_weights in weights:
        for start in range(0, input_neurons, 4):
            lanes = neuron_weights[start:start + 4]
            words.append(pack4(lanes))

    # Verify that every packed word reproduces its four original weights.
    recovered = []
    for word in words:
        recovered.extend(unpack4(word))

    expected = weights.astype(np.int16).reshape(-1).tolist()
    assert recovered == expected, f"Round-trip check failed for {filename}"

    path = out_dir / filename
    with open(path, "w") as f:
        for word in words:
            f.write(f"{word:08x}\n")

    print(f"{filename}: {len(words)} words; round-trip check passed")


# NumPy stores w1 as (784 inputs, 32 hidden neurons).
# Transpose so each hidden neuron's 784 weights are grouped together.
export_matrix("w1_dot4.hex", q["w1_q"].T)

# NumPy stores w2 as (32 hidden neurons, 10 output neurons).
# Transpose so each output neuron's 32 weights are grouped together.
export_matrix("w2_dot4.hex", q["w2_q"].T)

print("DOT4 weight packing completed successfully.")
print("Note: memory addresses and final hardware layout are not defined here.")
