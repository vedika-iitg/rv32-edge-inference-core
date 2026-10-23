// dashboard.js - wires the page together and draws the answer: digit,
// scores, hidden neurons, the four-engine race, counters and the stress test.
// Every number shown for an engine is what the board sent (ENG lines);
// the "Python" check is model.js run on the same 784 bytes.
// Mini demo, Vedika.
"use strict";

const $ = (id) => document.getElementById(id);
const ENGINES = [
  { key: "plain",  label: "plain",     what: "RV32I only, software multiply", color: "var(--plain)" },
  { key: "dot4",   label: "DOT4",      what: "4 int8 MACs per instruction",   color: "var(--dot4)" },
  { key: "loop",   label: "+ hw loop", what: "+ lp.setup, rqrelu, argmax",    color: "var(--loop)" },
  { key: "sparse", label: "+ zero-skip", what: "only words with ink",         color: "var(--sparse)" },
];

let board = null, busy = false, stopStress = false, lastPx = null, lastLabel = null;

// ---- UART log ------------------------------------------------------------
function log(text, cls = "") {
  const el = $("log"), line = document.createElement("div");
  line.className = cls; line.textContent = (cls === "tx" ? "→ " : cls === "rx" ? "← " : "") + text;
  el.appendChild(line);
  while (el.childNodes.length > 400) el.removeChild(el.firstChild);
  el.scrollTop = el.scrollHeight;
}

// ---- connecting ------------------------------------------------------------
function setMode(kind) {
  const m = $("mode");
  m.className = "badge " + kind;
  m.textContent = kind === "live" ? "LIVE: FPGA" : kind === "practice" ? "PRACTICE: simulated numbers" : "NOT CONNECTED";
  $("send").disabled = !board; $("stress").disabled = !board;
}

$("connect").onclick = async () => {
  if (!SerialBoard.supported()) {
    log("This browser has no Web Serial. Use Chrome or Edge on a laptop, opened through http://localhost (see demo/README.md).", "err");
    return;
  }
  try {
    const b = new SerialBoard(log);
    await b.connect();
    board = b; setMode("live");
    log("connected at 115200 8N1. If no prompt appears, press CPU RESET on the board.", "info");
  } catch (e) { log("could not open the port: " + e.message, "err"); }
};
$("practice").onclick = async () => {
  board = new PracticeBoard(log); await board.connect(); setMode("practice");
};

// ---- input -------------------------------------------------------------------
const pad = new DrawPad($("pad"), () => { lastLabel = null; showSeen(pad.pixels()); if ($("auto").checked) send(); });
$("clear").onclick = () => { pad.clear(); showSeen(null); lastLabel = null; };
$("sample").onclick = () => {
  const n = Math.floor(Math.random() * NRV_MODEL.count);
  const px = NRV_MODEL.image(n);
  pad.show(px); lastLabel = NRV_MODEL.label(n);
  showSeen(px, true); log(`MNIST test image ${n}, label ${lastLabel}`, "info");
  if ($("auto").checked) send();
};
const cam = new Camera($("video"));
$("cam").onclick = async () => {
  if (cam.on) {
    cam.stop(); $("video").style.display = "none"; $("camBox").style.display = "none";
    $("pad").style.display = "block"; $("snap").style.display = "none"; $("cam").textContent = "Camera";
    return;
  }
  try {
    await cam.start();
    $("video").style.display = "block"; $("camBox").style.display = "block"; $("pad").style.display = "none";
    $("snap").style.display = ""; $("cam").textContent = "Stop camera";
    log("camera on: hold a digit written with a thick marker inside the orange box, then Capture", "info");
  } catch (e) { log("camera: " + e.message, "err"); }
};
$("snap").onclick = () => {
  cam.capture($("pad"));
  $("cam").onclick();                                    // back to the pad, showing the capture
  lastLabel = null; showSeen(pad.pixels()); send();
};

// the 28x28 image as sent, with the zero-skip words outlined
function showSeen(px, exact = false) {
  lastPx = px && (exact ? Uint8Array.from(px) : px);
  if (!busy) {                                           // a new image: the old answer no longer applies
    $("digit").textContent = "–"; $("digit").style.color = "var(--text)";
    $("verdict").innerHTML = px ? "Not sent yet." : "Draw a digit and send it.";
  }
  const c = $("seen"), k = c.getContext("2d");
  const big = 6; c.width = c.height = 28 * big;
  k.fillStyle = "#000"; k.fillRect(0, 0, c.width, c.height);
  if (!px) { $("seenNote").firstChild.textContent = "28 × 28 pixels = 196 words of 4 pixels."; return; }
  let nz = 0;
  for (let y = 0; y < 28; y++)
    for (let x = 0; x < 28; x++) { const v = px[y * 28 + x]; k.fillStyle = `rgb(${v},${v},${v})`; k.fillRect(x * big, y * big, big, big); }
  k.lineWidth = 1;
  for (let w = 0; w < 196; w++) {
    const y = Math.floor(w / 7), x = (w % 7) * 4;
    const ink = (px[y * 28 + x] >> 1) | (px[y * 28 + x + 1] >> 1) | (px[y * 28 + x + 2] >> 1) | (px[y * 28 + x + 3] >> 1);
    if (ink) { nz++; k.strokeStyle = "#3fb950"; k.strokeRect(x * big + .5, y * big + .5, 4 * big - 1, big - 1); }
  }
  $("seenNote").firstChild.textContent = `${nz} of 196 words have ink: zero-skip does ${Math.round(100 * nz / 196)}% of layer 1.`;
}

// ---- one image -----------------------------------------------------------------
async function send() {
  if (!board) { log("connect the FPGA (or start practice mode) first", "err"); return; }
  if (busy) return;
  const px = lastPx;
  if (!px) { log("nothing to send: the pad is empty (a blank image would come back as 7, the model's bias)", "info"); return; }
  busy = true; $("send").disabled = true;
  try {
    const r = await board.classify(px, "i");
    showAnswer(px, r);
  } catch (e) { log(e.message, "err"); }
  busy = false; $("send").disabled = false;
}
$("send").onclick = send;

function showAnswer(px, r) {
  const g = NRV_MODEL.infer(px);
  const same = g.digit === r.digit && r.hidden && r.hidden.every((v, j) => v === g.hidden[j]) &&
               r.scores && r.scores.every((v, k) => v === g.scores[k]);
  $("digit").textContent = r.digit;
  $("digit").style.color = same && !r.mismatch ? "var(--text)" : "var(--bad)";
  let v = same ? `<span class="ok">✓ Python golden model gives ${g.digit}, and the same 32 hidden values and 10 scores</span>`
               : `<span class="badtext">✗ Python says ${g.digit}: the board's answer differs</span>`;
  if (r.mismatch) v += `<br><span class="badtext">the board's four engines disagreed (MISMATCH)</span>`;
  if (lastLabel !== null) v += `<br>MNIST label: ${lastLabel} ${lastLabel === r.digit ? '<span class="ok">correct</span>' : '<span class="warntext">the model is wrong on this one</span>'}`;
  v += `<br><span class="note">round trip ${r.roundTripMs.toFixed(0)} ms, of which the UART needs about 68 ms for the image</span>`;
  $("verdict").innerHTML = v;
  drawScores(r.scores || Array.from(g.scores), r.digit);
  drawHidden(r.hidden || Array.from(g.hidden));
  race(r.engines);
}

function drawScores(s, win) {
  const max = Math.max(...s.map(Math.abs), 1);
  $("scores").innerHTML = s.map((v, k) => {
    const w = (50 * Math.abs(v)) / max, left = v >= 0 ? 50 : 50 - w;
    return `<div>${k}</div><div class="bar"><b></b><i class="${k === win ? "win" : ""}" style="left:${left}%;width:${w}%"></i></div><span>${v}</span>`;
  }).join("");
}

function drawHidden(h) {
  $("hidden").innerHTML = h.map((v) => {
    const a = v / 127;
    return `<div title="${v}" style="background:rgba(188,140,255,${0.08 + 0.92 * a})">${v || ""}</div>`;
  }).join("");
}

// ---- the race -------------------------------------------------------------------
$("lanes").innerHTML = ENGINES.map((e) => `
  <div class="lane"><div class="name">${e.label}<span class="what">${e.what}</span></div>
    <div class="track"><i id="bar-${e.key}" style="background:${e.color}"></i></div>
    <div class="num mono" id="num-${e.key}">–</div></div>`).join("");

let raceTimer = null;
function race(eng) {
  const mhz = +$("mhz").value || 50;
  const base = eng.plain ? eng.plain.cycles : null;
  const longest = Math.max(...ENGINES.filter((e) => eng[e.key]).map((e) => eng[e.key].cycles));
  const ms = (c) => (c / (mhz * 1000));
  const fmt = (t) => (t >= 10 ? t.toFixed(1) : t >= 1 ? t.toFixed(2) : t.toFixed(3)) + " ms";
  ENGINES.forEach((e) => { $("bar-" + e.key).style.width = "0"; $("num-" + e.key).innerHTML = eng[e.key] ? "running…" : "–"; });
  if (raceTimer) cancelAnimationFrame(raceTimer);
  const T = 2500, t0 = performance.now();
  const step = (now) => {
    const f = Math.min(1, (now - t0) / T), done = longest * f;
    ENGINES.forEach((e) => {
      const x = eng[e.key]; if (!x) return;
      $("bar-" + e.key).style.width = (100 * Math.min(done, x.cycles)) / longest + "%";
      if (done >= x.cycles && !$("num-" + e.key).dataset.done) {
        $("num-" + e.key).dataset.done = 1;
        const sp = base ? Math.round(base / x.cycles) : null;
        $("num-" + e.key).innerHTML = `<b>${x.cycles.toLocaleString("en-US")}</b> cycles · ${fmt(ms(x.cycles))}` +
          (sp && e.key !== "plain" ? `<br><span class="speed">${sp}×</span> faster` : "");
      }
    });
    if (f < 1) raceTimer = requestAnimationFrame(step);
  };
  ENGINES.forEach((e) => delete $("num-" + e.key).dataset.done);
  raceTimer = requestAnimationFrame(step);
  $("raceNote").textContent = base
    ? `Bars grow at the same number of cycles per second. At ${mhz} MHz the plain core needs ${fmt(ms(base))}; with every NeuroRV feature ${fmt(ms(eng.sparse.cycles))}.`
    : "Zero-skip engine only (fast mode).";
  $("ctr").tBodies[0].innerHTML = ENGINES.filter((e) => eng[e.key]).map((e) => {
    const x = eng[e.key];
    return `<tr><td>${e.label}</td><td>${x.cycles.toLocaleString("en-US")}</td><td>${x.instret.toLocaleString("en-US")}</td>` +
      `<td>${x.dot4.toLocaleString("en-US")}</td><td>${(x.cycles / x.instret).toFixed(2)}</td>` +
      `<td>${(NRV_MODEL.MACS / x.cycles).toFixed(3)}</td><td>${fmt(ms(x.cycles))}</td></tr>`;
  }).join("");
}

// ---- stress test ------------------------------------------------------------------
$("stress").onclick = async () => {
  if (!board || busy) return;
  busy = true; stopStress = false;
  $("stress").disabled = true; $("stop").disabled = false; $("send").disabled = true;
  const grid = $("grid"); grid.innerHTML = "";
  let n = 0, match = 0, correct = 0, cyc = 0;
  const t0 = performance.now();
  for (let i = 0; i < NRV_MODEL.count && !stopStress; i++) {
    const px = NRV_MODEL.image(i), label = NRV_MODEL.label(i);
    const c = document.createElement("canvas"); c.width = c.height = 28;
    const im = c.getContext("2d").createImageData(28, 28);
    for (let p = 0; p < 784; p++) im.data.set([px[p], px[p], px[p], 255], 4 * p);
    c.getContext("2d").putImageData(im, 0, 0);
    grid.appendChild(c);
    let r;
    try { r = await board.classify(px, "f"); } catch (e) { log(e.message, "err"); break; }
    const g = NRV_MODEL.infer(px);
    const same = r.digit === g.digit && r.hidden.every((v, j) => v === g.hidden[j]);
    n++; match += same; correct += r.digit === label; cyc += r.engines.sparse.cycles;
    c.className = !same ? "bad" : r.digit === label ? "good" : "wrong";
    c.title = `#${i}: board ${r.digit}, Python ${g.digit}, label ${label}, ${r.engines.sparse.cycles} cycles`;
    $("sDone").textContent = n;
    $("sMatch").textContent = `${match}/${n}`;
    $("sAcc").textContent = `${correct}/${n}`;
    $("sCyc").textContent = Math.round(cyc / n).toLocaleString("en-US");
    $("sRate").textContent = (n / ((performance.now() - t0) / 1000)).toFixed(1);
    pad.show(px); showSeen(px, true); lastLabel = label;
    $("digit").textContent = r.digit; $("digit").style.color = same ? "var(--text)" : "var(--bad)";
    $("verdict").innerHTML = `stress test image ${i}, label ${label}<br>` +
      (same ? `<span class="ok">✓ same as Python (${g.digit})</span>` : `<span class="badtext">✗ Python says ${g.digit}</span>`);
    drawScores(r.scores, r.digit); drawHidden(r.hidden);
  }
  log(`stress test: ${n} images, board = Python on ${match}, correct vs label ${correct}`, "info");
  busy = false; $("stress").disabled = false; $("stop").disabled = true; $("send").disabled = false;
};
$("stop").onclick = () => { stopStress = true; };

drawScores(Array(10).fill(0), -1);
drawHidden(Array(32).fill(0));
setMode("off");
log("NeuroRV Studio ready. Connect the FPGA (mnist_demo bitstream) or start practice mode.", "info");
