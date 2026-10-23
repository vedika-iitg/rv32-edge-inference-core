// board.js - the laptop end of the UART: talks to sw/tests/mnist_demo.c on
// the Nexys A7 through the browser's Web Serial API (Chrome or Edge), or to a
// practice board in JavaScript when no board is connected.
//
// Link: USB-UART, 115200 baud, 8N1 (rtl/uart_peripheral.v, divisor 434 at
// 50 MHz). One image = 1 command byte + 784 pixel bytes = 785 x 10 bits =
// about 68 ms on the wire. The board's answer is text lines:
//   ENG <name> <cycles> <instret> <dot4 count> <digit>     one per engine
//   IMG <non-zero words> <ink pixels>
//   HID <64 hex characters = 32 hidden values>
//   SCO <10 signed scores>
//   RESULT DIGIT=<d> [MISMATCH]
// Mini demo, Hasini.
"use strict";

// Parse the lines of one answer into a result object (shared by both boards)
function parseAnswer(lines) {
  const r = { engines: {}, hidden: null, scores: null, digit: -1, mismatch: false, nz: 0, ink: 0 };
  for (const line of lines) {
    const f = line.trim().split(/\s+/);
    if (f[0] === "ENG") {
      r.engines[f[1]] = { cycles: +f[2], instret: +f[3], dot4: +f[4], digit: +f[5] };
    } else if (f[0] === "IMG") {
      r.nz = +f[1]; r.ink = +f[2];
    } else if (f[0] === "HID") {
      r.hidden = Array.from({ length: 32 }, (_, j) => parseInt(f[1].substr(2 * j, 2), 16));
    } else if (f[0] === "SCO") {
      r.scores = f.slice(1, 11).map(Number);
    } else if (f[0] === "RESULT") {
      r.digit = +(/DIGIT=(\d)/.exec(line) || [0, -1])[1];
      r.mismatch = /MISMATCH/.test(line);
    }
  }
  return r;
}

class SerialBoard {
  constructor(log) { this.log = log; this.lines = []; this.waiters = []; this.practice = false; }

  static supported() { return "serial" in navigator; }

  async connect() {
    this.port = await navigator.serial.requestPort();      // the browser asks which port
    await this.port.open({ baudRate: 115200, dataBits: 8, parity: "none", stopBits: 1 });
    this.writer = this.port.writable.getWriter();
    this.readLoop();
    await this.writer.write(new Uint8Array([13]));          // any key: the board re-prints its prompt
  }

  async readLoop() {
    const reader = this.port.readable.getReader();
    const dec = new TextDecoder();
    let buf = "";
    try {
      for (;;) {
        const { value, done } = await reader.read();
        if (done) break;
        buf += dec.decode(value, { stream: true });
        let n;
        while ((n = buf.indexOf("\n")) >= 0) {
          const line = buf.slice(0, n).replace(/\r$/, "");
          buf = buf.slice(n + 1);
          this.log(line, "rx");
          this.lines.push(line);
          this.waiters.forEach((w) => w());
        }
      }
    } catch (e) {
      this.log("serial read stopped: " + e.message, "err");
    }
  }

  // send 'i' (all four engines) or 'f' (zero-skip only) + 784 pixels, then
  // collect lines until RESULT. Times out if the board does not answer.
  async classify(px, cmd = "i", timeoutMs = 4000) {
    this.lines = [];
    const msg = new Uint8Array(785);
    msg[0] = cmd.charCodeAt(0);
    msg.set(px, 1);
    const t0 = performance.now();
    await this.writer.write(msg);
    this.log(`sent '${cmd}' + 784 pixel bytes`, "tx");
    return new Promise((resolve, reject) => {
      const check = () => {
        const i = this.lines.findIndex((l) => l.startsWith("RESULT"));
        if (i >= 0) {
          clearTimeout(timer);
          this.waiters = this.waiters.filter((w) => w !== check);
          const r = parseAnswer(this.lines.slice(0, i + 1));
          r.roundTripMs = performance.now() - t0;
          resolve(r);
        }
      };
      const timer = setTimeout(() => {
        this.waiters = this.waiters.filter((w) => w !== check);
        reject(new Error("no RESULT line from the board in " + timeoutMs / 1000 +
                         " s. Is mnist_demo on the board? Press CPU RESET and try again."));
      }, timeoutMs);
      this.waiters.push(check);
    });
  }
}

// Practice board: the same answers, computed here. The digit, hidden values
// and scores come from the real model (model.js); the cycle counts come from
// formulas fitted to the RTL simulation of mnist_demo (21 Oct), so they are
// close to, but not, a measurement. The page says PRACTICE while it is used.
class PracticeBoard {
  constructor(log) { this.log = log; this.practice = true; }
  async connect() { this.log("practice board: no FPGA, numbers from the simulation", "info"); }

  async classify(px, cmd = "i") {
    const g = NRV_MODEL.infer(px);
    const n = Math.max(g.nz, 1);
    const eng = {
      plain:  { cycles: 3870050, instret: 2818487, dot4: 0 },
      dot4:   { cycles: 52313, instret: 39468, dot4: 6352 },
      loop:   { cycles: 26342, instret: 26041, dot4: 6352 },
      sparse: { cycles: 3451 + 193 * n, instret: 2366 + 195 * n, dot4: 80 + 32 * n },
    };
    const names = cmd === "f" ? ["sparse"] : ["plain", "dot4", "loop", "sparse"];
    const lines = names.map((k) => `ENG ${k} ${eng[k].cycles} ${eng[k].instret} ${eng[k].dot4} ${g.digit}`);
    lines.push(`IMG ${g.nz} ${g.ink}`);
    lines.push("HID " + Array.from(g.hidden, (v) => v.toString(16).padStart(2, "0").toUpperCase()).join(""));
    lines.push("SCO " + Array.from(g.scores).join(" "));
    lines.push("RESULT DIGIT=" + g.digit);
    this.log(`sent '${cmd}' + 784 pixel bytes (practice)`, "tx");
    // the real link needs about 68 ms for the image, plus the answer
    await new Promise((res) => setTimeout(res, 70 + lines.join("\n").length * 0.087));
    lines.forEach((l) => this.log(l, "rx"));
    const r = parseAnswer(lines);
    r.roundTripMs = 70 + lines.join("\n").length * 0.087;
    return r;
  }
}
