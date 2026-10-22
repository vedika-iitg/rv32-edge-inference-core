#!/bin/sh
# mnist_100.sh MNIST_NPZ [BATCHES] - milestone M6: MNIST in simulation matches
# Python on 100 test images. Runs sw/tests/mnist.c ('d' = dot4 path) on the
# whole system in Icarus, 10 images per run; mnist.c compares every digit with
# what the Python int8 model predicts and prints MNIST OK only if all match.
# Takes about 40 s per batch of 10. Run from the repo root. Week 3, Bhuvana.
#   sh tools/mnist_100.sh ~/mnist.npz
set -e
NPZ=${1:?usage: mnist_100.sh path/to/mnist.npz [batches]}
B=${2:-10}
pass=0
b=0
while [ $b -lt $B ]; do
    python3 tools/gen_mnist_header.py --mnist "$NPZ" --first $((b * 10)) --count 10 | tail -1
    if sh tools/run_soc.sh mnist "MNIST OK" d | grep -q "^PASS"; then
        pass=$((pass + 1)); echo "  batch $b: PASS"
    else
        echo "  batch $b: FAIL"
    fi
    b=$((b + 1))
done
git checkout -q -- sw/include/mnist_images.h 2>/dev/null || true   # back to images 0-9
echo "$pass of $B batches ($((pass * 10)) images) equal to Python"
[ $pass -eq $B ]
