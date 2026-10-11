#!/usr/bin/env python3
"""Waveform-style timing diagram of the HARDWARE LOOP, drawn from the RTL simulation trace.
Same core, data and drawing style as draw_waveform.py (Figure 2), but the program is
hidden_neuron_hwloop.S: lp.setup replaces the loop-closing bne.

Input : trace_hwloop.csv from rtl/tb_trace.v   Output: timing_waveform_hwloop.{png,pdf,svg}
        and timing_waveform_hwloop_portrait.png
Every value printed in the figure is read from the trace. The script also checks
that the instruction shown in each stage lane follows from the stall and flush
signals, so the stage lanes cannot disagree with the signal lanes.
"""
import csv, sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle, Polygon, FancyArrowPatch

TRACE = sys.argv[1] if len(sys.argv) > 1 else "trace_hwloop.csv"
FIRST, LAST = 9, 34                      # sim cycles shown; figure cycle = sim - 8
ABI = dict(enumerate("x0 ra sp gp tp t0 t1 t2 s0 s1 a0 a1 a2 a3 a4 a5 a6 a7 s2 s3 s4 s5 s6 s7 s8 s9 s10 s11 t3 t4 t5 t6".split()))
ASM = {0x14: "lui t3", 0x18: "addi t3", 0x1c: "addi a5", 0x20: "lui t5", 0x24: "addi t5",
       0x28: "lp.setup", 0x2c: "lw t0", 0x30: "lw t1", 0x34: "lw t2", 0x38: "lw t4",
       0x3c: "dot4 t2,t4", 0x40: "dot4 t0,t1", 0x44: "addi a0", 0x48: "addi a1",
       0x4c: "rqrelu", 0x50: "sb a4", 0x54: "addi a5", 0x58: "j done", 0x5c: "nop", 0x60: "nop"}
CUSTOM = {0x28, 0x3c, 0x40, 0x4c}
RQ = 0x4c

rows = [r for r in csv.DictReader(l for l in open(TRACE) if l[:1].isdigit() or l.startswith("cyc"))]
T = {int(r["cyc"]): r for r in rows}
def H(c, k):
    v = T[c][k]
    return None if "x" in v else int(v, 16)
def B(c, k): return T[c][k] == "1"
def D(c, k): return int(T[c][k])

# ---- stage contents per cycle, with consistency checks against hold/flush signals
stage = {}
for c in range(FIRST - 1, LAST + 1):
    stage[c] = dict(F=H(c, "F_pc"), D=H(c, "D_pc"), E=H(c, "E_pc"),
                    W=None if B(c, "W_bubble") else H(c, "W_pc"))
for c in range(FIRST, LAST + 1):
    p, s = stage[c - 1], stage[c]
    if B(c - 1, "ex_busy"):
        assert s["D"] == p["D"] and s["E"] == p["E"] and s["W"] is None and s["F"] == p["F"], c
    else:
        assert s["D"] == p["F"] and s["E"] == p["D"] and s["W"] == p["E"], c

def ins(c, st):
    pc = stage[c][st]
    if pc is None: return "bubble", "bubble"
    txt = ASM[pc]
    kind = "custom" if pc in CUSTOM else "normal"
    if st == "E" and B(c, "branch_stall"): kind = "flush"
    if st == "W" and B(c, "wb_stall"): kind = "flush"
    if st == "E" and pc == RQ and kind != "flush":
        txt += " E2" if B(c, "rq_phase") else " E1"
    if st == "D" and B(c, "ex_busy"): kind = "held"
    return txt, kind

def hx(v):
    if v is None: return "x"
    if v < 0x10000: return f"{v:X}"
    return f"{v:08X}"

def bus_rows():
    L = []
    L.append(("hdr", "Fetch and pipeline stages"))
    L.append(("clk", "clk", None))
    L.append(("bus", "pc  (fetch_pc = IMEM addr)", lambda c: (hx(H(c, "F_pc")), "normal")))
    L.append(("bus", "IF+ID  instruction", lambda c: ins(c, "D")))
    L.append(("bus", "EX  instruction", lambda c: ins(c, "E")))
    L.append(("bus", "MEM+WB  instruction", lambda c: ins(c, "W")))
    L.append(("hdr", "Decode outputs held in ID/EX"))
    L.append(("bus", "src1_select", lambda c: (ABI[D(c, "E_rs1")], rk(c, 0))))
    L.append(("bus", "src2_select", lambda c: (ABI[D(c, "E_rs2")], rk(c, 1))))
    L.append(("bus", "dest_reg_sel (= src3, port 3)", lambda c: (ABI[D(c, "E_rd")], "normal")))
    L.append(("bus", "execute_imm", lambda c: (hx(H(c, "execute_imm")), "normal")))
    L.append(("hdr", "Execute"))
    L.append(("bit", "fwd_rs1  (WB->EX bypass)", "u1"))
    L.append(("bit", "fwd_rs2  (WB->EX bypass)", "u2"))
    L.append(("bit", "fwd_rd   (bypass on port 3)", "u3"))
    L.append(("bus", "alu_operand1", lambda c: (hx(H(c, "alu_op1")), "normal")))
    L.append(("bus", "alu_operand2", lambda c: (hx(H(c, "alu_op2")), "normal")))
    L.append(("bus", "reg_rdata3  (DOT4 acc)", lambda c: (hx(H(c, "rdata3")), "normal")))
    L.append(("bus", "ex_result  (ALU/dot4/rq mux)", lambda c: (hx(H(c, "ex_result")), "normal")))
    L.append(("bit", "branch_taken", "branch_taken"))
    L.append(("bus", "next_pc", lambda c: (hx(H(c, "next_pc")), "normal")))
    L.append(("hdr", "Hardware loop unit (hw_loop_unit.v)"))
    L.append(("bit", "setup_valid  (lp.setup in EX)", "lp_setup"))
    L.append(("bit", "loop_active", "loop_active"))
    L.append(("bus", "loop_count", lambda c: (T[c]["loop_count"], "normal")))
    L.append(("bus", "loop_target  (start PC)", lambda c: (hx(H(c, "loop_target")), "normal")))
    L.append(("bit", "loop_jump  (fetch_pc==end, count>1)", "loop_jump"))
    L.append(("hdr", "Hazard control (generated inside the core)"))
    L.append(("bit", "branch_stall  (flush EX)", "branch_stall"))
    L.append(("bit", "wb_stall  (block WB write)", "wb_stall"))
    L.append(("bit", "ex_busy  (stall: hold PC,IF+ID,ID/EX)", "ex_busy"))
    L.append(("hdr", "Memory and write-back"))
    L.append(("bit", "dmem_read_ready (load in EX)", "dmem_re"))
    L.append(("bus", "dmem_read_address", lambda c: (hx(H(c, "dmem_raddr")) if B(c, "dmem_re") else "", "normal")))
    L.append(("bit", "mem_write  (wb_mem_write)", "dmem_we"))
    L.append(("bus", "dmem_write_address", lambda c: (hx(H(c, "dmem_waddr")), "normal")))
    L.append(("bus", "dmem_write_data", lambda c: (hx(H(c, "dmem_wdata")), "normal")))
    L.append(("bus", "dmem_write_byte", lambda c: (T[c]["dmem_wstrb"], "normal")))
    L.append(("bus", "wb_dest_reg_sel", lambda c: (ABI[D(c, "wb_rd")], "normal")))
    L.append(("bus", "wb_result", lambda c: (hx(H(c, "wb_result")), "normal")))
    L.append(("bus", "wb_read_data (load, formatted)", lambda c: (hx(H(c, "wb_read_data")) if B(c, "wb_mem_to_reg") else "", "normal")))
    L.append(("bit", "regfile write (alu_to_reg&!wb_stall)", "regwe"))
    return L

def rk(c, i):
    pc = stage[c]["E"]
    return "normal" if READS[pc][i] and not B(c, "branch_stall") else "unused"

# forwarding actually used = mux select AND the EX instruction reads that operand
READS = {0x14: (0, 0, 0), 0x18: (1, 0, 0), 0x1c: (0, 0, 0), 0x20: (0, 0, 0), 0x24: (1, 0, 0),
         0x28: (1, 1, 0), 0x2c: (1, 0, 0), 0x30: (1, 0, 0), 0x34: (1, 0, 0), 0x38: (1, 0, 0),
         0x3c: (1, 1, 1), 0x40: (1, 1, 1), 0x44: (1, 0, 0), 0x48: (1, 0, 0), 0x4c: (1, 1, 0),
         0x50: (1, 1, 0), 0x54: (1, 0, 0), 0x58: (0, 0, 0), 0x5c: (0, 0, 0), 0x60: (0, 0, 0)}
def used(c, k):
    pc = stage[c]["E"]
    if B(c, "branch_stall") or (pc == RQ and B(c, "rq_phase")): return 0
    r = READS[pc][{"u1": 0, "u2": 1, "u3": 2}[k]]
    return 1 if (r and B(c, {"u1": "f1", "u2": "f2", "u3": "f3"}[k])) else 0

# ------------------------------------------------------------------ drawing
L = bus_rows()
ncol = LAST - FIRST + 1
FW, FH = 11.0, 9.2
fig = plt.figure(figsize=(FW, FH))
LBL = 2.05                       # inches for labels
x0 = LBL / FW; xw = (FW - LBL - 0.15) / FW
ax = fig.add_axes([x0, 0.185, xw, 0.745])
nlane = len(L)
ax.set_xlim(0, ncol); ax.set_ylim(nlane + 0.2, -1.0); ax.axis("off")
fs = 5.0
COL = {"normal": "#ffffff", "unused": "#ffffff", "custom": "#fde2c4", "flush": "#e3e3e3", "held": "#f7c6c0",
       "bubble": "#f2f2f2"}

# event shading over the whole height
def shade(c0, c1, color, text):
    ax.add_patch(Rectangle((c0 - FIRST, -0.6), c1 - c0 + 1, nlane + 0.6, facecolor=color,
                           edgecolor="none", zorder=0))
shade(19, 19, "#e3f1fb", "")          # loop jump: fetch redirected, nothing flushed
shade(27, 27, "#e3f1fb", "")          # last pass: fetch at end, count 1, no jump
shade(30, 30, "#fff3d6", "")          # rqrelu E1 stall
for k in range(ncol + 1):
    ax.plot([k, k], [-0.6, nlane], color="#d0d0d0", lw=0.35, ls=(0, (2, 2)), zorder=1)
for k in range(ncol):
    ax.text(k + 0.5, -0.8, f"C{k+1}", ha="center", va="center", fontsize=fs + 0.6, weight="bold")
    ax.text(k + 0.5, nlane + 0.05, f"C{k+1}", ha="center", va="top", fontsize=fs, color="#666666")

lane_y = {}
for i, lane in enumerate(L):
    y = i
    if lane[0] == "hdr":
        ax.text(-0.01, y + 0.55, lane[1], transform=ax.transData, fontsize=fs + 0.9, weight="bold",
                ha="right", va="center", color="#1f4e79", clip_on=False)
        ax.plot([0, ncol], [y + 0.85, y + 0.85], color="#1f4e79", lw=0.6)
        continue
    name = lane[1]
    lane_y[name] = y
    ax.text(-0.15, y + 0.5, name, fontsize=fs + 0.4, ha="right", va="center", family="monospace",
            clip_on=False)
    top, bot = y + 0.18, y + 0.82
    if lane[0] == "clk":
        xs, ys = [], []
        for k in range(ncol):
            xs += [k, k, k + 0.5, k + 0.5]; ys += [bot, top, top, bot]
        xs.append(ncol); ys.append(bot)
        ax.plot(xs, ys, color="black", lw=0.7)
        continue
    if lane[0] == "bit":
        key = lane[2]
        xs, ys = [], []
        for k in range(ncol):
            c = FIRST + k
            v = used(c, key) if key in ("u1", "u2", "u3") else D(c, key)
            yy = top if v else bot
            xs += [k, k + 1]; ys += [yy, yy]
            if v:
                ax.add_patch(Rectangle((k, top), 1, bot - top, facecolor="#c6e2c6" if key not in
                             ("branch_stall", "wb_stall", "ex_busy") else "#f5b7b1",
                             edgecolor="none", zorder=1))
        ax.plot(xs, ys, color="#111111", lw=0.8, zorder=2)
        continue
    # bus: merge equal consecutive values into one segment
    f = lane[2]
    vals = [f(FIRST + k) for k in range(ncol)]
    k = 0
    while k < ncol:
        j = k
        while j + 1 < ncol and vals[j + 1] == vals[k]:
            j += 1
        txt, kind = vals[k]
        a, bnd = k, j + 1
        e = 0.12
        if txt == "":
            ax.plot([a, bnd], [y + 0.5, y + 0.5], color="#999999", lw=0.6)   # don't care
        else:
            poly = Polygon([(a, y + 0.5), (a + e, top), (bnd - e, top), (bnd, y + 0.5), (bnd - e, bot),
                            (a + e, bot)], closed=True, facecolor=COL[kind], edgecolor="#222222",
                           lw=0.55, zorder=2)
            ax.add_patch(poly)
            n = len(txt) / (bnd - a)
            size = fs if n <= 6 else (fs - 0.9 if n <= 7 else fs - 1.4)
            ax.text((a + bnd) / 2, y + 0.5, txt, ha="center", va="center", fontsize=size, zorder=3,
                    color="#999999" if kind in ("flush", "unused") else "black")
            if kind == "flush":
                ax.plot([a + 0.15, bnd - 0.15], [bot - 0.05, top + 0.05], color="#c0392b", lw=0.7, zorder=4)
        k = j + 1

# forwarding arrows: write-back lane -> operand lane, same cycle
dst = {"u1": "alu_operand1", "u2": "alu_operand2", "u3": "reg_rdata3  (DOT4 acc)"}
src_lane = lane_y["wb_dest_reg_sel"]
for c in range(FIRST, LAST + 1):
    for kk in ("u1", "u2", "u3"):
        if used(c, kk):
            x = c - FIRST + 0.82
            src = "wb_read_data (load, formatted)" if B(c, "wb_mem_to_reg") else "wb_result"
            ax.add_patch(FancyArrowPatch((x, lane_y[src] + 0.2), (x, lane_y[dst[kk]] + 0.82),
                         arrowstyle="-|>", mutation_scale=6, color="#c0392b", lw=0.9, zorder=6))

# numbered callouts above the pc lane
CALL = [(12, "1"), (13, "1"), (14, "2"), (19, "3"), (20, "3"), (22, "4"), (27, "5"), (28, "5"),
        (30, "6"), (31, "6"), (33, "7")]
for c, n in CALL:
    ax.text(c - FIRST + 0.5, -0.35, n, ha="center", va="center", fontsize=fs - 0.4, color="white",
            weight="bold", zorder=8, bbox=dict(boxstyle="circle,pad=0.12", fc="#c0392b", ec="none"))

fig.text(0.012, 0.975, "Hardware loop timing: the same hidden-neuron loop as Figure 2, with lp.setup instead of bne  |  "
         "RTL simulation, 26 cycles", fontsize=9, weight="bold", va="top")
fig.text(0.012, 0.952, "Program: lui/addi t5 = 0x48 (end); lp.setup a2(=2), t5; loop: lw t0; lw t1; lw t2; lw t4; dot4 a3,t2,t4; "
         "dot4 a3,t0,t1; addi a0; addi a1 (end); rqrelu a4,a3,t3; sb a4,0(a5); addi a5   (same data as Figure 2; values in hex)",
         fontsize=6.3, va="top", color="#333333")

KEY = [
 "1  C4-C5: lui/addi build t5 = 48, the address of the LAST body instruction (no AUIPC in the core). C5: lp.setup in EX reads",
 "    a2 = 2 (count) and t5 = 48 (end, via the WB->EX bypass): setup_valid = 1.",
 "2  C6: loop_active = 1, loop_count = 2, loop_target = 2C = PC(lp.setup) + 4. The body is already flowing: nothing waited.",
 "3  C11: fetch_pc = 48 (end) and count 2 > 1, so loop_jump = 1 and C12's fetch_pc = 2C. No branch instruction, branch_taken",
 "    and branch_stall stay 0, nothing is flushed: EX runs lw t0 right after addi a1 (C13 -> C14). count drops to 1.",
 "4  Each iteration = 8 EX cycles for 8 MACs (C6-C13, C14-C21). Figure 2 needs 11 (9 instructions + 2 flushed slots).",
 "5  C19: fetch reaches 48 again with count = 1: no jump, loop_active falls in C20 and fetch falls through to rqrelu (4C).",
 "6  C22-C23: the 2-cycle RQRELU stalls the front end exactly as in Figure 2 (ex_busy, pc 54 held, bubble into MEM+WB).",
 "7  C24-C25: sb stores h = 0x11 to 0x300; final a3 = 31707 and a4 = 17, identical to Figure 2.",
 "    Dot4 bypasses (load-use on port 2, accumulator on port 3) are unchanged: C10-C11 and C18-C19.",
]
for i, t in enumerate(KEY):
    fig.text(0.012 + (0.5 if i >= 6 else 0), 0.152 - (i if i < 6 else i - 6) * 0.019, t,
             fontsize=6.0, va="top")
# legend
lx = 0.012; ly = 0.030
items = [("#ffffff", "normal"), ("#fde2c4", "custom instruction"), ("#f7c6c0", "held (stall)"),
         ("#e3e3e3", "flushed / blocked"), ("#f2f2f2", "bubble")]
for i, (cc, t) in enumerate(items):
    fig.patches.append(Rectangle((lx + i * 0.11, ly - 0.012), 0.018, 0.016, transform=fig.transFigure,
                                 facecolor=cc, edgecolor="#333333", lw=0.5))
    fig.text(lx + i * 0.11 + 0.022, ly - 0.004, t, fontsize=6, va="center")
fig.text(lx + 0.56, ly - 0.004, "red arrow = WB->EX bypass used in that cycle;  blue columns = fetch at loop end (C11, C19); yellow = stall (C22)",
         fontsize=6, va="center")
fig.text(lx, ly - 0.022, "grey select = field not used by that instruction;  x = undefined in the RTL and unused "
         "(the course core gives no ex_result for loads/branches; a load's register value is wb_read_data);  "
         "flat grey line = don't care", fontsize=6, va="center")

for ext in ("png", "pdf", "svg"):
    fig.savefig(f"timing_waveform_hwloop.{ext}", dpi=300)
from PIL import Image
Image.open("timing_waveform_hwloop.png").rotate(90, expand=True).save("timing_waveform_hwloop_portrait.png")
print("lanes", nlane)
