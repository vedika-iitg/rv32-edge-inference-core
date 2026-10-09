
import numpy as np
from pathlib import Path

# Load the trained and quantized model.
q = np.load("weights_int8.npz")

out = Path("exported_weights")
out.mkdir(exist_ok=True)

def write_hex(filename, values, bits):
    """Write one signed integer per line as a two's-complement hex word."""
    values = np.asarray(values).reshape(-1).astype(np.int64)
    mask = (1 << bits) - 1
    digits = bits // 4

    with open(out / filename, "w") as f:
        for value in values:
            f.write(f"{int(value) & mask:0{digits}x}\n")

# Export weights as 8-bit two's-complement values.
write_hex("w1.hex", q["w1_q"], 8)
write_hex("w2.hex", q["w2_q"], 8)

# Export biases as 32-bit two's-complement values.
write_hex("b1.hex", q["b1_q"], 32)
write_hex("b2.hex", q["b2_q"], 32)

# Save the requantisation constants for reference.
with open(out / "requant_params.txt", "w") as f:
    f.write(f"M = {int(q['M'])}\n")
    f.write(f"S = {int(q['S'])}\n")

print("Export complete.")
for filename in ["w1.hex", "w2.hex", "b1.hex", "b2.hex"]:
    path = out / filename
    print(f"{filename}: {sum(1 for _ in open(path))} lines")
print(f"Requantisation: M={int(q['M'])}, S={int(q['S'])}")
print(f"Output folder: {out.resolve()}")
