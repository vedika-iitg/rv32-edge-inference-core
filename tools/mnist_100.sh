#!/bin/sh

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
