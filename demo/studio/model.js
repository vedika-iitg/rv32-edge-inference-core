// model.js - the int8 MNIST network (784-32-10) in JavaScript, bit for bit the
// same arithmetic as the Python golden model and sw/tests/mnist_demo.c.
// The page uses it to check every answer the board sends back, and the
// practice board (board.js) uses it when no board is connected.
// Data: data.js (tools/gen_studio_data.py). Mini demo, Bhuvana.
"use strict";

const NRV_MODEL = (() => {
  const D = window.NRV_DATA;
  const bytes = (b64) => Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
  const W1 = new Int8Array(bytes(D.W1).buffer);          // [j*784 + i]
  const W2 = new Int8Array(bytes(D.W2).buffer);          // [k*32 + j]
  const B1 = new Int32Array(bytes(D.B1).buffer);
  const B2 = new Int32Array(bytes(D.B2).buffer);
  const images = bytes(D.images);
  const labels = bytes(D.labels);
  // M * acc needs up to ~45 bits, more than a JS bitwise op allows, so the
  // requantise step uses BigInt: (acc * M) >> S, the same as int64 in C
  const M = BigInt(D.M), S = BigInt(D.S);

  // px: 784 bytes 0..255 as sent over the UART; the board halves them first
  function infer(px) {
    const x = new Int32Array(784);
    let ink = 0, nz = 0;
    for (let i = 0; i < 784; i++) { x[i] = px[i] >> 1; if (x[i]) ink++; }
    for (let w = 0; w < 196; w++)
      if (x[4 * w] | x[4 * w + 1] | x[4 * w + 2] | x[4 * w + 3]) nz++;
    const h = new Int32Array(32);
    for (let j = 0; j < 32; j++) {
      let acc = B1[j];
      for (let i = 0; i < 784; i++) acc += x[i] * W1[j * 784 + i];
      const v = Number((BigInt(acc) * M) >> S);
      h[j] = v < 0 ? 0 : v > 127 ? 127 : v;
    }
    const scores = new Int32Array(10);
    let digit = 0;
    for (let k = 0; k < 10; k++) {
      let acc = B2[k];
      for (let j = 0; j < 32; j++) acc += h[j] * W2[k * 32 + j];
      scores[k] = acc;
      if (acc > scores[digit]) digit = k;                 // first index on a tie
    }
    return { digit, hidden: h, scores, nz, ink };
  }

  return {
    infer,
    count: D.count,
    image: (n) => images.subarray(n * 784, n * 784 + 784),
    label: (n) => labels[n],
    MACS: 784 * 32 + 32 * 10,                              // 25,408 per image
  };
})();
