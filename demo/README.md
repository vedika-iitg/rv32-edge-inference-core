# Mini demo (27 Oct): how to run it

One bitstream (`mnist_demo`), one web page (`demo/studio/`), and the board's own switches. Mini demo, Yukta.

## 1. The bitstream

```
make -C sw mnist_demo          # sw/build/mnist_demo/imem.hex + dmem.hex (xPack: add CROSS=riscv-none-elf-)
```

In Vivado: design sources = every `.v` in `rtl/` and `rtl/core/` (now with `rtl/board_io.v`), constraints = `constraints/nexys_a7.xdc`, and the two hex files (untick "copy sources"). Check the synthesis log for `$readmemh` errors, then implement and check **WNS ≥ 0**.

## 2. Input and output at a glance

| | How |
|---|---|
| **Input 1: laptop** | Draw a digit on the page (mouse, touchpad, pen) or hold one up to the laptop's webcam. The page turns it into 28×28 pixels (MNIST style: 20×20 box, centred on its centre of mass) and sends 1 command byte + 784 pixel bytes over the USB-UART at 115200 baud (about 68 ms). |
| **Input 2: board only** | SW3–SW0 = built-in test image 0–9, SW5–SW4 = engine (00 plain, 01 DOT4, 10 + hw loop, 11 + zero-skip). **BTNC** runs it. **BTNR** runs all four engines, 1.5 s each, so the 7-seg counts down from about 3,870,000 cycles to 9,000–18,000 (zero-skip; depends on the image, e.g. image 3: 3,870,052 → 52,315 → 26,341 → 17,540). |
| **Output 1: board** | 7-seg: leftmost digit = the prediction, right 7 digits = cycles in decimal. LED13–LED0 = confidence bar (gap between the best and second-best score, 512 per LED). LED15 = exception, LED14 = bus error. SW15 up = LEDs show the PC (debug). |
| **Output 2: laptop** | The page shows the digit, all 10 scores, the 32 hidden neurons, a race of the four engines with their cycle counts, instructions, DOT4 count, CPI and MACs per cycle, and checks every answer against the Python model. |

## 3. The page (NeuroRV Studio)

Use **Chrome or Edge** on the laptop (Web Serial is not in Firefox or Safari). Serve the folder from localhost, because the browser only allows the serial port and the camera from a secure page:

```
cd demo/studio
python -m http.server 8000          # Windows: py -m http.server 8000
```

Open http://localhost:8000, press **Connect FPGA**, pick the board's COM port. Close `uart_listen.py` or any other terminal first: only one program can hold the port. Press CPU RESET if the prompt line does not appear in the terminal pane.

- **Practice mode** works without a board: the digit, scores and hidden values are real (computed by `model.js`); the cycle counts are formulas fitted to the RTL simulation. The badge says PRACTICE the whole time. Use it to rehearse.
- **Send when I lift the pen** sends as soon as you finish a stroke. Untick it for digits with two strokes (4, 5, 7 with a bar).
- **Camera**: a thick black marker on white paper, even light, the digit filling the orange box. Then **Capture**. Treat it as a bonus: lighting changes the result.
- **Run 100 test images**: MNIST test images 0–99 through the zero-skip engine, about 11 per second (the UART is the limit, not the core). Green = correct, orange = the model is wrong (images 8 and 61 for our model, which Python gets wrong too), red = the board differs from Python (must never happen).
- `data.js` is generated: `python3 tools/gen_studio_data.py --mnist mnist.npz` (needs numpy). It is committed, so the laptop needs no Python packages to run the page.

## 4. Without the page

```
python3 tools/send_image.py COM5 --mnist mnist.npz --index 7    # sends 'i' + 784 bytes, prints the answer
python3 tools/uart_listen.py COM5                                # then type t: the 10 built-in images, 4 engines each
```

## 5. Simulation

```
sh tools/check_all.sh                     # includes the zero-skip run on test image 0 (scores equal to Python)
CYCLES=6000000 sh tools/run_soc.sh mnist_demo RESULT i tests/vectors/mnist_test0.hex     # all four engines, ~5 min
```
