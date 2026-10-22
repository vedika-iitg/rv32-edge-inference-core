#!/usr/bin/env python3
"""Send an MNIST image over UART to the NeuroRV board or write hex for simulation."""

import argparse
import os
import sys
import time
import urllib.request
import numpy as np

try:
    import serial
    from serial.tools import list_ports
except ImportError:
    serial = None
    list_ports = None

MNIST_URL = "https://storage.googleapis.com/tensorflow/tf-keras-datasets/mnist.npz"
REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def load_mnist():
    path = os.path.join(REPO_ROOT, "mnist.npz")
    if not os.path.exists(path):
        if os.path.exists("mnist.npz"):
            path = "mnist.npz"
        else:
            print("Downloading MNIST dataset...")
            urllib.request.urlretrieve(MNIST_URL, path)
    d = np.load(path)
    return d["x_test"], d["y_test"]


def draw_ascii(pixels):
    for r in range(28):
        row = pixels[r * 28:(r + 1) * 28]
        line = "".join("#" if p > 128 else ("." if p > 0 else " ") for p in row)
        print(line)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", nargs="?", help="serial port, e.g. COM3 or /dev/ttyUSB0")
    parser.add_argument("--baud", type=int, default=115200)
    parser.add_argument("--index", type=int, default=0, help="MNIST test image index (default: 0)")
    parser.add_argument("--write-hex", nargs="?", const="tests/vectors/mnist_test0.hex",
                        metavar="FILE", help="write image as hex file (default: tests/vectors/mnist_test0.hex)")
    parser.add_argument("--draw", action="store_true", help="draw image as ASCII art in terminal")
    args = parser.parse_args()

    x_test, y_test = load_mnist()
    img = x_test[args.index].flatten()
    label = y_test[args.index]

    if args.draw or (args.write_hex is None and not args.port):
        print(f"MNIST Test Image #{args.index} (Label: {label}):")
        draw_ascii(img)

    if args.write_hex:
        out_path = args.write_hex
        if not os.path.isabs(out_path):
            out_path = os.path.join(REPO_ROOT, out_path)
        os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
        with open(out_path, "w") as f:
            for b in img:
                f.write(f"{int(b):02x}\n")
        print(f"Wrote {len(img)} bytes to {out_path}")
        if not args.port:
            return 0

    if not args.port:
        if not args.write_hex:
            print("\nSpecify a serial port to send image, or --write-hex to export hex.")
        return 0

    if serial is None:
        parser.error("pyserial is required to send over UART: pip install pyserial")

    try:
        with serial.Serial(args.port, args.baud, timeout=1.0) as ser:
            print(f"Connected to {args.port} at {args.baud} baud.")
            time.sleep(0.1)
            ser.write(b"i")
            ser.flush()
            ser.write(img.tobytes())
            ser.flush()
            print("Sent 784 pixels. Waiting for board response...")

            while True:
                data = ser.read(256)
                if data:
                    sys.stdout.write(data.decode("utf-8", errors="replace"))
                    sys.stdout.flush()
    except KeyboardInterrupt:
        print("\nStopped.")
    except serial.SerialException as exc:
        print(f"Serial error: {exc}", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
