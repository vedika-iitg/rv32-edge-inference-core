// input.js - where the image comes from: a drawing pad (mouse, touchpad,
// pen or finger), the laptop's webcam pointed at a digit on paper, or an
// MNIST test image. Every source ends in toMnist(), which makes the picture
// look like the training data before it is sent:
//   1. white ink on black, grey levels 0..255
//   2. cut to the bounding box of the ink
//   3. scaled so the longer side is 20 pixels (MNIST digits sit in a 20x20 box)
//   4. placed in a 28x28 frame with its centre of mass at the centre
// Skipping these steps is the usual reason a drawn "1" comes back as a 7.
// Mini demo, Vidhathri.
"use strict";

// ---- the 28x28 conversion -------------------------------------------------
function toMnist(canvas) {
  const W = canvas.width, H = canvas.height;
  const src = canvas.getContext("2d").getImageData(0, 0, W, H).data;
  let x0 = W, y0 = H, x1 = -1, y1 = -1;
  for (let y = 0; y < H; y++)
    for (let x = 0; x < W; x++)
      if (src[4 * (y * W + x)] > 30) {
        if (x < x0) x0 = x; if (x > x1) x1 = x;
        if (y < y0) y0 = y; if (y > y1) y1 = y;
      }
  if (x1 < 0) return null;                               // nothing drawn
  const bw = x1 - x0 + 1, bh = y1 - y0 + 1;
  const scale = 20 / Math.max(bw, bh);
  const tw = Math.max(1, Math.round(bw * scale)), th = Math.max(1, Math.round(bh * scale));

  // shrink in steps of at most 2x, so thin strokes are averaged, not dropped
  let cur = document.createElement("canvas");
  cur.width = bw; cur.height = bh;
  cur.getContext("2d").drawImage(canvas, x0, y0, bw, bh, 0, 0, bw, bh);
  while (cur.width / 2 > tw || cur.height / 2 > th) {
    const nx = document.createElement("canvas");
    nx.width = Math.max(tw, Math.round(cur.width / 2));
    nx.height = Math.max(th, Math.round(cur.height / 2));
    const c = nx.getContext("2d");
    c.imageSmoothingEnabled = true; c.imageSmoothingQuality = "high";
    c.drawImage(cur, 0, 0, nx.width, nx.height);
    cur = nx;
  }
  const small = document.createElement("canvas");
  small.width = tw; small.height = th;
  const sc = small.getContext("2d");
  sc.imageSmoothingEnabled = true; sc.imageSmoothingQuality = "high";
  sc.drawImage(cur, 0, 0, tw, th);
  const s = sc.getImageData(0, 0, tw, th).data;

  // centre of mass of the ink
  let m = 0, mx = 0, my = 0;
  for (let y = 0; y < th; y++)
    for (let x = 0; x < tw; x++) { const v = s[4 * (y * tw + x)]; m += v; mx += v * x; my += v * y; }
  const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
  const ox = clamp(Math.round(14 - mx / m), 0, 28 - tw);
  const oy = clamp(Math.round(14 - my / m), 0, 28 - th);
  const px = new Uint8Array(784);
  for (let y = 0; y < th; y++)
    for (let x = 0; x < tw; x++) px[(y + oy) * 28 + x + ox] = s[4 * (y * tw + x)];
  return px;
}

// ---- drawing pad ------------------------------------------------------------
class DrawPad {
  constructor(canvas, onChange) {
    this.c = canvas; this.ctx = canvas.getContext("2d"); this.onChange = onChange;
    this.clear();
    let down = false, last = null;
    const pos = (e) => {
      const r = canvas.getBoundingClientRect();
      return [(e.clientX - r.left) * canvas.width / r.width, (e.clientY - r.top) * canvas.height / r.height];
    };
    canvas.addEventListener("pointerdown", (e) => {
      down = true; last = pos(e); canvas.setPointerCapture(e.pointerId); this.stroke(last, last);
    });
    canvas.addEventListener("pointermove", (e) => {
      if (!down) return;
      const p = pos(e); this.stroke(last, p); last = p;
    });
    const up = () => { if (down) { down = false; this.onChange(); } };
    canvas.addEventListener("pointerup", up);
    canvas.addEventListener("pointercancel", up);
  }
  stroke(a, b) {
    const k = this.ctx;
    k.strokeStyle = "#fff"; k.lineWidth = this.c.width * 0.075;   // about MNIST's stroke width after scaling
    k.lineCap = "round"; k.lineJoin = "round";
    k.beginPath(); k.moveTo(a[0], a[1]); k.lineTo(b[0], b[1]); k.stroke();
  }
  clear() { this.ctx.fillStyle = "#000"; this.ctx.fillRect(0, 0, this.c.width, this.c.height); }
  // show a 28x28 image on the pad (MNIST samples, camera captures)
  show(px) {
    const t = document.createElement("canvas"); t.width = t.height = 28;
    const tc = t.getContext("2d"), im = tc.createImageData(28, 28);
    for (let i = 0; i < 784; i++) { im.data.set([px[i], px[i], px[i], 255], 4 * i); }
    tc.putImageData(im, 0, 0);
    this.clear(); this.ctx.imageSmoothingEnabled = false;
    this.ctx.drawImage(t, 0, 0, this.c.width, this.c.height);
  }
  pixels() { return toMnist(this.c); }
}

// ---- webcam: a digit written on paper ----------------------------------------
// Dark ink on light paper, so we invert: ink = background - pixel. The
// background is the median of the frame (most of it is paper). Anything less
// than 35% of the darkest stroke is treated as paper texture or shadow.
// Works best with a thick black marker, even light and the digit filling the
// middle square of the frame.
class Camera {
  constructor(video) { this.v = video; this.on = false; }
  async start() {
    this.stream = await navigator.mediaDevices.getUserMedia({ video: { width: 640, height: 480 } });
    this.v.srcObject = this.stream; await this.v.play(); this.on = true;
  }
  stop() { if (this.stream) this.stream.getTracks().forEach((t) => t.stop()); this.on = false; }
  // grab the centre square of the frame, as white-on-black, into `canvas`
  capture(canvas) {
    const vw = this.v.videoWidth, vh = this.v.videoHeight, side = Math.min(vw, vh) * 0.6;
    const W = canvas.width, ctx = canvas.getContext("2d");
    ctx.drawImage(this.v, (vw - side) / 2, (vh - side) / 2, side, side, 0, 0, W, W);
    const im = ctx.getImageData(0, 0, W, W), d = im.data, n = W * W;
    const g = new Float32Array(n);
    for (let i = 0; i < n; i++) g[i] = 0.299 * d[4 * i] + 0.587 * d[4 * i + 1] + 0.114 * d[4 * i + 2];
    const bg = Float32Array.from(g).sort()[n >> 1];
    let peak = 1;
    for (let i = 0; i < n; i++) { g[i] = Math.max(0, bg - g[i]); if (g[i] > peak) peak = g[i]; }
    for (let i = 0; i < n; i++) {
      const v = g[i] < 0.35 * peak ? 0 : Math.min(255, (255 * g[i]) / (0.7 * peak));
      d.set([v, v, v, 255], 4 * i);
    }
    ctx.putImageData(im, 0, 0);
  }
}
