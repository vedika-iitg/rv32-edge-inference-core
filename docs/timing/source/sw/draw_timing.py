#!/usr/bin/env python3
"""Draw the Section 2 timing diagram from the per-cycle simulation trace.

Input : t.csv  (one line per clock cycle, printed by rtl/tb_trace.v)
Output: timing_diagram.{png,pdf,svg}

Every cell in the figure comes from the trace; nothing is typed in by hand
except the assembly text for each PC. The script also re-derives which
instruction is in which stage from the hold/flush signals and checks that
against the PCs the RTL reports, so a drawing bug cannot go unnoticed.
"""
import csv, sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle, FancyArrowPatch

TRACE = sys.argv[1] if len(sys.argv) > 1 else "trace.csv"
FIRST, LAST = 9, 34          # simulation cycles shown (diagram cycle 1 = sim cycle 9)

ASM = {
    0x14: ("lui",    "t3, 2",           None, None, None, "t3"),
    0x18: ("addi",   "t3, t3, 1060",    "t3", None, None, "t3"),
    0x1c: ("addi",   "a5, x0, 0x300",   None, None, None, "a5"),
    0x20: ("lw",     "t0, 0(a0)",       "a0", None, None, "t0"),
    0x24: ("lw",     "t1, 0(a1)",       "a1", None, None, "t1"),
    0x28: ("lw",     "t2, 4(a0)",       "a0", None, None, "t2"),
    0x2c: ("lw",     "t4, 4(a1)",       "a1", None, None, "t4"),
    0x30: ("dot4",   "a3, t2, t4",      "t2", "t4", "a3", "a3"),
    0x34: ("dot4",   "a3, t0, t1",      "t0", "t1", "a3", "a3"),
    0x38: ("addi",   "a0, a0, 8",       "a0", None, None, "a0"),
    0x3c: ("addi",   "a1, a1, 8",       "a1", None, None, "a1"),
    0x40: ("bne",    "a1, a2, loop",    "a1", "a2", None, None),
    0x44: ("rqrelu", "a4, a3, t3",      "a3", "t3", None, "a4"),
    0x48: ("sb",     "a4, 0(a5)",       "a5", "a4", None, None),
    0x4c: ("addi",   "a5, a5, 1",       "a5", None, None, "a5"),
    0x50: ("jal",    "x0, done   (j done)", None, None, None, None),
    0x54: ("nop",    "(padding)", None, None, None, None),
}
REGNUM = {"t0": 5, "t1": 6, "t2": 7, "a0": 10, "a1": 11, "a2": 12, "a3": 13,
          "a4": 14, "a5": 15, "t3": 28, "t4": 29}

rows = [r for r in csv.DictReader(l for l in open(TRACE) if l[:1].isdigit() or l.startswith("cyc"))]
T = {int(r["cyc"]): r for r in rows}
h = lambda c, k: int(T[c][k], 16)
b = lambda c, k: T[c][k] == "1"

# ---------------------------------------------------------------- pipeline model
# Follow each dynamic instruction through F -> D -> E -> W using only the hold
# (ex_busy) and the trace's fetch PC, then check against the RTL's own PCs.
inst = []                     # list of dicts: pc, stages{cycle: label}
def new(pc, c):
    inst.append({"pc": pc, "st": {}, "first": c}); return len(inst) - 1

F = D = E = W = None
start = FIRST - 3
F = new(h(start, "F_pc"), start)          # seed from the trace a few cycles early
D = new(h(start, "D_pc"), start)
E = new(h(start, "E_pc"), start)
W = new(h(start, "W_pc"), start)
for c in range(start, LAST + 1):
    if c > start:
        busy_prev = b(c - 1, "ex_busy")
        if busy_prev:                      # front end held, bubble into W
            W = None
        else:
            W, E, D = E, D, F
            F = new(h(c, "F_pc"), c)
    # consistency checks against the RTL
    assert inst[F]["pc"] == h(c, "F_pc"), ("F", c)
    assert inst[D]["pc"] == h(c, "D_pc"), ("D", c)
    assert inst[E]["pc"] == h(c, "E_pc"), ("E", c)
    if W is None: assert b(c, "W_bubble"), ("bubble", c)
    else:         assert inst[W]["pc"] == h(c, "W_pc") and not b(c, "W_bubble"), ("W", c)
    busy = b(c, "ex_busy")
    for idx, st in ((F, "F"), (D, "D")):
        inst[idx]["st"][c] = st + ("*" if busy else "")          # * = held this cycle
    e = "E"
    if inst[E]["pc"] == 0x44 and not b(c, "branch_stall"):
        e = "E2" if b(c, "rq_phase") else "E1"
    if b(c, "branch_stall"): e = "Ex"                              # flushed in EX
    inst[E]["st"][c] = e
    if W is not None:
        inst[W]["st"][c] = "Wx" if b(c, "wb_stall") else "W"
    else:
        pass

# drop instances not visible in the window, keep program order
vis = [i for i in inst if any(FIRST <= c <= LAST for c in i["st"])]
# ------------------------------------------------------------- hazards from trace
fwd = []      # (cycle, consumer_row, producer_row, reg, kind)
row_of = {id(i): n for n, i in enumerate(vis)}
def at(c, stage):
    for n, i in enumerate(vis):
        s = i["st"].get(c, "")
        if s.startswith(stage): return n, i
    return None, None
for c in range(FIRST, LAST + 1):
    ne, ie = at(c, "E"); nw, iw = at(c, "W")
    if ie is None or iw is None: continue
    if ie["st"][c] in ("Ex", "E2"): continue
    if iw["st"][c] != "W": continue
    m, ops, rs1, rs2, rd3, dst = ASM[ie["pc"]]
    pdst = ASM[iw["pc"]][5]
    flags = {"f1": rs1, "f2": rs2, "f3": rd3}
    for f, reg in flags.items():
        if reg and b(c, f):
            assert pdst == reg, (c, f, reg, pdst)
            kind = "load" if ASM[iw["pc"]][0] == "lw" else "alu"
            fwd.append((c, ne, nw, reg, f))
    # every operand the bypass did not supply must come from the register file;
    # check no operand that needed the bypass missed it
    for f, reg in flags.items():
        if reg and pdst == reg: assert b(c, f), ("missed bypass", c, reg)

# ------------------------------------------------------------------- drawing
C0 = {"F": "#deebf7", "D": "#9ecae1", "E": "#a1d99b", "E1": "#fdae6b", "E2": "#fdd0a2",
      "W": "#bcbddc", "Ex": "#e0e0e0", "Wx": "#e0e0e0"}
ncol = LAST - FIRST + 1
nrow = len(vis)
LBLW = 7.6                     # width (in cell units) of the instruction label column
fig_w, fig_h = 7.5, 10.0
fig = plt.figure(figsize=(fig_w, fig_h))
ax = fig.add_axes([0.0, 0.0, 1.0, 1.0])
ax.set_xlim(-LBLW - 0.2, ncol + 0.3)
total_units_y = 51.8
ax.set_ylim(total_units_y, -1.2)
ax.axis("off")
fs = 6.4

ax.text(-LBLW, -0.55, "Figure 2. Cycle-by-cycle timing of the hidden-neuron inner loop on the NeuroRV core "
        "(RTL simulation)", fontsize=8.2, weight="bold", va="center")

# column header
y0 = 0.6
for k in range(ncol):
    ax.text(k + 0.5, y0, str(k + 1), ha="center", va="center", fontsize=fs, weight="bold")
ax.text(-LBLW, y0, "PC  instruction", fontsize=fs, va="center", weight="bold", family="monospace")
ax.text(-0.15, y0, "cycle", fontsize=fs, va="center", ha="right", weight="bold")
ytop = 1.2
for n, i in enumerate(vis):
    y = ytop + n
    pc = i["pc"]; m, ops = ASM[pc][0], ASM[pc][1]
    wrong = any(s in ("Ex",) for s in i["st"].values())
    tag = ""
    if wrong: tag = "  wrong path"
    col = "#888888" if (wrong or pc in (0x54,)) else "black"
    if 0x20 <= pc <= 0x40 and not wrong:
        it = 1 if min(i["st"]) < 20 else 2
        tag = f"  it{it}"
    ax.text(-LBLW, y + 0.5, f"{pc:02X}  {m:<6s} {ops}", fontsize=fs, va="center", family="monospace", color=col)
    ax.text(-0.15, y + 0.5, tag.strip(), fontsize=fs - 1.2, va="center", ha="right", color="#666666", style="italic")
    if n % 2 == 0:
        ax.add_patch(Rectangle((0, y), ncol, 1, facecolor="#f7f7f7", edgecolor="none", zorder=0))
    for c, s in i["st"].items():
        if not FIRST <= c <= LAST: continue
        x = c - FIRST
        base = s.rstrip("*")
        held = s.endswith("*")
        fc = C0[base]
        ax.add_patch(Rectangle((x + 0.04, y + 0.08), 0.92, 0.84, facecolor=fc,
                               edgecolor="#c0392b" if held else "#555555",
                               lw=1.1 if held else 0.5, hatch="////" if held else None, zorder=2))
        label = {"Ex": "E", "Wx": "W"}.get(base, base)
        ax.text(x + 0.5, y + 0.5, label, ha="center", va="center", fontsize=fs - (0.8 if len(label) > 1 else 0),
                zorder=3, color="#777777" if base in ("Ex", "Wx") else "black")
        if base in ("Ex", "Wx"):
            ax.plot([x + 0.12, x + 0.88], [y + 0.16, y + 0.84], color="#c0392b", lw=0.8, zorder=4)
# grid lines
yb = ytop + nrow
for k in range(ncol + 1):
    ax.plot([k, k], [ytop, yb], color="#dddddd", lw=0.4, zorder=1)

# forwarding arrows (producer W cell -> consumer E cell, same cycle)
for (c, ne, nw, reg, f) in fwd:
    x = c - FIRST + 0.5
    ya, yb2 = ytop + nw + 0.85, ytop + ne + 0.15
    port = {"f1": "rs1", "f2": "rs2", "f3": "rd"}[f]
    ax.add_patch(FancyArrowPatch((x + 0.3, ya), (x + 0.3, yb2), arrowstyle="-|>", mutation_scale=7,
                                 color="#c0392b", lw=1.3, zorder=5,
                                 connectionstyle="arc3,rad=-0.6"))

# numbered callouts: (sim cycle, pc of row, number)
def row_for(pc, c):
    for n, i in enumerate(vis):
        if i["pc"] == pc and c in i["st"]: return n
    raise KeyError((pc, c))
CALL = [(9, 0x18, "1"), (15, 0x30, "2"), (16, 0x34, "3"), (19, 0x40, "4"),
        (20, 0x44, "5"), (26, 0x30, "2"), (27, 0x34, "3"), (30, 0x40, "6"),
        (31, 0x44, "7"), (33, 0x48, "8")]
for c, pc, num in CALL:
    n = row_for(pc, c)
    x = c - FIRST; y = ytop + n
    ax.text(x + 0.2, y + 0.3, num, ha="center", va="center", fontsize=fs - 2.2, color="white", weight="bold", zorder=7,
            bbox=dict(boxstyle="circle,pad=0.1", fc="#c0392b", ec="none"))

# ------------------------------------------------------------- signal waveforms
wy = yb + 1.0
ax.text(-LBLW, wy - 0.35, "Control signals from the same simulation (high = 1)", fontsize=fs + 0.6, weight="bold",
        va="center")
LANES = [
    ("clk", None),
    ("fetch_pc (IMEM address)", "F_pc"),
    ("ex_busy  (RQRELU E1: hold front end)", "ex_busy"),
    ("branch_taken (EX)", "branch_taken"),
    ("branch_stall (flush EX)", "branch_stall"),
    ("wb_stall (block WB write)", "wb_stall"),
    ("bypass WB->EX on rs1 *", "u1"),
    ("bypass WB->EX on rs2 *", "u2"),
    ("bypass WB->EX on rd (3rd port) *", "u3"),
    ("dmem read enable (load in EX)", "dmem_re"),
    ("dmem write enable (store in WB)", "dmem_we"),
    ("regfile write enable (WB)", "regwe"),
]
used = {}
for (c, ne, nw, reg, f) in fwd:
    used[(c, {"f1": "u1", "f2": "u2", "f3": "u3"}[f])] = True
def val(c, key):
    if key in ("u1", "u2", "u3"): return 1 if used.get((c, key)) else 0
    return int(T[c][key])
for li, (name, key) in enumerate(LANES):
    y = wy + li * 0.95
    ax.text(-LBLW, y + 0.45, name, fontsize=fs - 0.3, va="center", family="monospace")
    if key is None:                         # clock: rising edge at each column boundary
        xs, ys = [], []
        for k in range(ncol):
            xs += [k, k, k + 0.5, k + 0.5]; ys += [y + 0.8, y + 0.15, y + 0.15, y + 0.8]
        xs.append(ncol); ys.append(y + 0.8)
        ax.plot(xs, ys, color="black", lw=0.6, drawstyle="default")
        continue
    if key == "F_pc":
        for k in range(ncol):
            c = FIRST + k
            v = h(c, "F_pc")
            same_prev = k > 0 and h(c - 1, "F_pc") == v
            ax.plot([k + 0.08, k + 1 - 0.08], [y + 0.15, y + 0.15], color="black", lw=0.6)
            ax.plot([k + 0.08, k + 1 - 0.08], [y + 0.8, y + 0.8], color="black", lw=0.6)
            ax.plot([k, k + 0.08], [y + 0.475, y + 0.15], color="black", lw=0.6)
            ax.plot([k, k + 0.08], [y + 0.475, y + 0.8], color="black", lw=0.6)
            ax.plot([k + 0.92, k + 1], [y + 0.15, y + 0.475], color="black", lw=0.6)
            ax.plot([k + 0.92, k + 1], [y + 0.8, y + 0.475], color="black", lw=0.6)
            ax.text(k + 0.5, y + 0.475, f"{v:02X}", ha="center", va="center", fontsize=fs - 1.3,
                    color="#c0392b" if same_prev else "black")
        continue
    xs, ys = [], []
    for k in range(ncol):
        v = val(FIRST + k, key)
        yy = y + (0.15 if v else 0.8)
        xs += [k, k + 1]; ys += [yy, yy]
        if v:
            ax.add_patch(Rectangle((k, y + 0.15), 1, 0.65, facecolor="#fde0dd", edgecolor="none", zorder=1))
    ax.plot(xs, ys, color="black", lw=0.8, zorder=2)
for k in range(ncol + 1):
    ax.plot([k, k], [wy - 0.05, wy + len(LANES) * 0.95], color="#eeeeee", lw=0.4, zorder=0)

# ------------------------------------------------------------- legend and key
ky = wy + len(LANES) * 0.95 + 0.35
items = [("F", "F  PC on IMEM address"), ("D", "D  word out of IMEM, decoded"),
         ("E", "E  reg read + bypass, ALU/DOT4, branch, DMEM addr"),
         ("E1", "E1/E2  RQRELU: 2 EX cycles"),
         ("W", "W  load data, regfile write, DMEM store")]
x = 0 - LBLW
for i, (k, t) in enumerate(items):
    xx = -LBLW + (i % 3) * 11.0; yy = ky + (i // 3) * 0.9
    ax.add_patch(Rectangle((xx, yy + 0.1), 0.8, 0.7, facecolor=C0[k], edgecolor="#555555", lw=0.5))
    ax.text(xx + 1.0, yy + 0.45, t, fontsize=fs - 0.5, va="center")
xx = -LBLW + 2 * 11.0; yy = ky + 0.9
ax.add_patch(Rectangle((xx, yy + 0.1), 0.8, 0.7, facecolor="#9ecae1", edgecolor="#c0392b", lw=1.1, hatch="////"))
ax.text(xx + 1.0, yy + 0.45, "held (stall)", fontsize=fs - 0.5, va="center")
xx2 = xx + 4.4
ax.add_patch(Rectangle((xx2, yy + 0.1), 0.8, 0.7, facecolor="#e0e0e0", edgecolor="#555555", lw=0.5))
ax.plot([xx2 + 0.08, xx2 + 0.72], [yy + 0.16, yy + 0.74], color="#c0392b", lw=0.8)
ax.text(xx2 + 1.0, yy + 0.45, "flushed", fontsize=fs - 0.5, va="center")
xx3 = -LBLW; yy3 = ky + 1.8
ax.add_patch(FancyArrowPatch((xx3 + 0.4, yy3 + 0.05), (xx3 + 0.4, yy3 + 0.85), arrowstyle="-|>", mutation_scale=7,
                             color="#c0392b", lw=1.3, connectionstyle="arc3,rad=-0.6"))
ax.text(xx3 + 1.0, yy3 + 0.45, "WB->EX bypass: value goes from the producer's W cell to the consumer's E cell in the same cycle. "
        "All other operands come from the register file.", fontsize=fs - 0.5, va="center")

ky2 = ky + 3.2
KEY = [
 "1  ALU result forwarded WB->EX: lui t3 -> addi t3 (no stall).",
 "2  Load-use: lw t4 data goes BRAM -> load formatter -> bypass -> DOT4 in the next cycle (no stall).",
 "3  DOT4 accumulator a3 bypassed on the 3rd read port from the previous dot4 (no stall).",
 "4  bne needs a1 from the addi just before it: forwarded WB->EX; branch resolves in EX, taken.",
 "5  Control hazard: the 2 wrong-path instructions are flushed in EX (cycles 12-13) and their WB writes blocked (13-14).",
 "6  Last iteration: bne not taken, so no penalty (fetch simply continues).",
 "7  Structural hazard: RQRELU needs 2 EX cycles. In E1 ex_busy holds PC, IMEM output and ID/EX; a bubble goes to WB.",
 "8  sb gets a4 (RQRELU result) by WB->EX bypass; the byte is written to DMEM in sb's W cycle (26).",
 "*  bypass lanes = WB->EX mux selects the bypass AND the instruction reads that operand.",
]
for i, t in enumerate(KEY):
    ax.text(-LBLW, ky2 + i * 0.78, t, fontsize=fs - 0.2, va="center")

for ext in ("png", "pdf", "svg"):
    fig.savefig(f"timing_diagram.{ext}", dpi=300)
print("rows", nrow, "cols", ncol, "forwards", [(c - FIRST + 1, r, f) for c, _, _, r, f in fwd])
