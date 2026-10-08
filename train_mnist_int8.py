"""Train the 784-32-10 MNIST network and check its accuracy after int8 quantisation.

Needs only numpy (pip install numpy). Downloads MNIST (~11 MB) on first run.
Run:  python3 train_mnist_int8.py
Outputs: float accuracy, int8 (integer-only, bit-exact) accuracy, and weights_int8.npz.

The integer inference in `infer_int8` is the "golden model": the board must
produce exactly the same integers.
"""
import os
import urllib.request
import numpy as np

HIDDEN = 32
EPOCHS = 15
BATCH = 64
LR = 0.1
MNIST_URL = "https://storage.googleapis.com/tensorflow/tf-keras-datasets/mnist.npz"
HERE = os.path.dirname(os.path.abspath(__file__))


def load_mnist():
    path = os.path.join(HERE, "mnist.npz")
    if not os.path.exists(path):
        print("downloading MNIST ...")
        urllib.request.urlretrieve(MNIST_URL, path)
    d = np.load(path)
    return d["x_train"], d["y_train"], d["x_test"], d["y_test"]


def train(x, y, rng):
    """Plain mini-batch SGD with softmax cross-entropy. x is float in [0, 1]."""
    w1 = rng.normal(0, np.sqrt(2 / 784), (784, HIDDEN)).astype(np.float32)
    b1 = np.zeros(HIDDEN, np.float32)
    w2 = rng.normal(0, np.sqrt(2 / HIDDEN), (HIDDEN, 10)).astype(np.float32)
    b2 = np.zeros(10, np.float32)
    onehot = np.eye(10, dtype=np.float32)[y]
    for epoch in range(EPOCHS):
        lr = LR * (0.5 if epoch >= EPOCHS * 2 // 3 else 1.0)
        order = rng.permutation(len(x))
        for i in range(0, len(x), BATCH):
            idx = order[i:i + BATCH]
            xb, tb = x[idx], onehot[idx]
            h_pre = xb @ w1 + b1
            h = np.maximum(h_pre, 0)
            z = h @ w2 + b2
            p = np.exp(z - z.max(1, keepdims=True))
            p /= p.sum(1, keepdims=True)
            dz = (p - tb) / len(idx)
            dh = (dz @ w2.T) * (h_pre > 0)
            w2 -= lr * h.T @ dz
            b2 -= lr * dz.sum(0)
            w1 -= lr * xb.T @ dh
            b1 -= lr * dh.sum(0)
        print(f"epoch {epoch + 1}/{EPOCHS} done")
    return w1, b1, w2, b2


def infer_float(x, w1, b1, w2, b2):
    return (np.maximum(x @ w1 + b1, 0) @ w2 + b2).argmax(1)


def quantise(w1, b1, w2, b2):
    """Symmetric per-layer int8 weights; biases as int32 in the accumulator's scale.

    Input pixels are 0..255 and become x_q = pixel >> 1 (0..127), so one input
    unit is 2/255 of the float input. The hidden layer is requantised with a
    fixed-point multiplier M and shift S: h_q = clamp((acc * M) >> S, 0, 127).
    """
    s_x = 2 / 255
    s_w1 = np.abs(w1).max() / 127
    s_w2 = np.abs(w2).max() / 127
    w1_q = np.round(w1 / s_w1).astype(np.int8)
    w2_q = np.round(w2 / s_w2).astype(np.int8)
    b1_q = np.round(b1 / (s_x * s_w1)).astype(np.int32)

    # Pick the hidden scale so the largest hidden activation on the training
    # set maps to about 127 (done by the caller via `calib_max`).
    return dict(s_x=s_x, s_w1=s_w1, s_w2=s_w2, w1_q=w1_q, w2_q=w2_q, b1_q=b1_q)


def finish_quantise(q, b2, calib_max):
    s_h = calib_max / 127
    # acc1 is in units of s_x*s_w1; h_q = acc1 * (s_x*s_w1/s_h), as M / 2^S
    real_mult = q["s_x"] * q["s_w1"] / s_h
    S = 24
    M = int(round(real_mult * (1 << S)))
    q.update(s_h=s_h, M=M, S=S,
             b2_q=np.round(b2 / (s_h * q["s_w2"])).astype(np.int32))
    return q


def infer_int8(pixels_u8, q):
    """Integer-only inference: exactly what the processor computes."""
    x_q = (pixels_u8.reshape(len(pixels_u8), -1).astype(np.int32) >> 1)
    acc1 = x_q @ q["w1_q"].astype(np.int32) + q["b1_q"]           # DOT4 work
    h_q = np.clip((acc1.astype(np.int64) * q["M"]) >> q["S"], 0, 127)  # requantise + ReLU
    acc2 = h_q.astype(np.int32) @ q["w2_q"].astype(np.int32) + q["b2_q"]
    return acc2.argmax(1)                                          # argmax


def main():
    rng = np.random.default_rng(0)
    xtr_u8, ytr, xte_u8, yte = load_mnist()
    xtr = xtr_u8.reshape(-1, 784).astype(np.float32) / 255
    xte = xte_u8.reshape(-1, 784).astype(np.float32) / 255

    w1, b1, w2, b2 = train(xtr, ytr, rng)
    acc_f = (infer_float(xte, w1, b1, w2, b2) == yte).mean()

    q = quantise(w1, b1, w2, b2)
    calib = np.maximum(xtr[:10000] @ w1 + b1, 0).max()
    q = finish_quantise(q, b2, calib)
    acc_q = (infer_int8(xte_u8, q) == yte).mean()

    zero_frac = (xte_u8 == 0).mean()
    weight_bytes = q["w1_q"].size + q["w2_q"].size
    print(f"\nfloat accuracy : {acc_f * 100:.2f}%")
    print(f"int8 accuracy  : {acc_q * 100:.2f}%")
    print(f"MACs per image : {784 * HIDDEN + HIDDEN * 10}")
    print(f"int8 weights   : {weight_bytes} bytes (+ {4 * (HIDDEN + 10)} bytes of int32 bias)")
    print(f"zero pixels    : {zero_frac * 100:.1f}% of all test pixels")
    print(f"requantise     : h = clamp((acc * {q['M']}) >> {q['S']}, 0, 127)")

    np.savez(os.path.join(HERE, "weights_int8.npz"), **{k: v for k, v in q.items()})
    print("saved weights_int8.npz")


if __name__ == "__main__":
    main()
    
