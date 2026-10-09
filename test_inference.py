
import numpy as np
from train_mnist_int8 import infer_int8

# Load test data and the saved quantized model.
data = np.load("mnist.npz")
x_test = data["x_test"]
y_test = data["y_test"]

saved = np.load("weights_int8.npz")
q = {key: saved[key] for key in saved.files}

# Run inference on the complete test dataset.
predictions = infer_int8(x_test, q)

correct = predictions == y_test
num_correct = int(np.sum(correct))
num_images = len(y_test)

print("=== Full MNIST Int8 Inference Test ===")
print(f"Images tested: {num_images}")
print(f"Correct predictions: {num_correct}")
print(f"Incorrect predictions: {num_images - num_correct}")
print(f"Overall accuracy: {100 * num_correct / num_images:.2f}%")

print("\n=== Accuracy by Digit ===")
for digit in range(10):
    mask = y_test == digit
    digit_correct = int(np.sum(predictions[mask] == y_test[mask]))
    digit_total = int(np.sum(mask))
    print(
        f"Digit {digit}: {digit_correct}/{digit_total} "
        f"({100 * digit_correct / digit_total:.2f}%)"
    )

print("\n=== First 10 Incorrect Predictions ===")
wrong_indices = np.flatnonzero(~correct)

for i in wrong_indices[:10]:
    print(
        f"Image {i}: predicted={predictions[i]}, "
        f"actual={y_test[i]}"
    )

