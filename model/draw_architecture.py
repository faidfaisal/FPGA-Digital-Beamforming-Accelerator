from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyArrowPatch, FancyBboxPatch

OUT = Path(__file__).resolve().parents[1] / "docs" / "img"

BG = "#0D1117"
FG = "#E6EDF3"
MUTED = "#8B949E"
C_IN = "#0EA5E9"
C_DLY = "#06B6D4"
C_MUL = "#8B5CF6"
C_SUM = "#D946EF"
C_OUT = "#F59E0B"
C_CFG = "#22C55E"

plt.rcParams["font.family"] = "DejaVu Sans"

def box(ax, x, y, w, h, color, text, sub=None, fs=9.5):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0.02,rounding_size=0.12",
                                fc=color + "26", ec=color, lw=1.6))
    nl = text.count("\n") + (sub.count("\n") if sub else 0)
    dy = 0.12 + 0.13 * nl if sub else 0
    ax.text(x + w / 2, y + h / 2 + dy, text, ha="center", va="center",
            color=FG, fontsize=fs, fontweight="bold")
    if sub:
        ax.text(x + w / 2, y + h / 2 - 0.2 - 0.1 * nl, sub, ha="center", va="center",
                color=MUTED, fontsize=7.5)

def arrow(ax, x0, y0, x1, y1, color=MUTED, lw=1.3, style="-|>"):
    ax.add_patch(FancyArrowPatch((x0, y0), (x1, y1), arrowstyle=style, mutation_scale=10,
                                 color=color, lw=lw, shrinkA=0, shrinkB=0))

def main():
    fig, ax = plt.subplots(figsize=(13, 6.2))
    fig.patch.set_facecolor(BG)
    ax.set_facecolor(BG)
    ax.set_xlim(0, 15.5)
    ax.set_ylim(-0.6, 7.4)
    ax.axis("off")

    rows = [6.0, 4.9, 3.8, 1.9]
    labels = ["ch 0", "ch 1", "ch 2", "ch N-1"]

    box(ax, 0.2, 1.5, 1.4, 5.0, C_IN, "AXI4-S\nin", f"N×(I,Q)\n16-bit", fs=10)

    for y, lab in zip(rows, labels):
        arrow(ax, 1.6, y + 0.3, 2.1, y + 0.3)
        ax.text(1.62, y + 0.42, lab, color=MUTED, fontsize=7, ha="left")
        box(ax, 2.1, y, 2.0, 0.6, C_DLY, "z^-d  delay", "SRL32, 1 clk", fs=8.5)
        arrow(ax, 4.1, y + 0.3, 4.6, y + 0.3)
        box(ax, 4.6, y, 2.1, 0.6, C_MUL, "× w_k  cmult", "4×DSP48, 3 clk", fs=8.5)
        arrow(ax, 6.7, y + 0.3, 7.5, 3.95, color=C_MUL + "AA")
    ax.text(3.1, 3.05, "⋮", color=MUTED, fontsize=16, ha="center")
    ax.text(5.65, 3.05, "⋮", color=MUTED, fontsize=16, ha="center")

    box(ax, 7.5, 2.6, 2.0, 2.7, C_SUM, "Σ adder\ntree", "I & Q, +1 bit/level\nlog2(N) clk", fs=10)
    arrow(ax, 9.5, 3.95, 10.0, 3.95)
    box(ax, 10.0, 3.35, 2.0, 1.2, C_OUT, "round\n& saturate", ">>>(15+s), 2 clk", fs=9)
    arrow(ax, 12.0, 3.95, 12.4, 3.95)
    box(ax, 12.4, 3.35, 1.3, 1.2, C_OUT, "out\nFIFO", "32 deep", fs=9)
    arrow(ax, 13.7, 3.95, 14.1, 3.95)
    box(ax, 14.1, 2.85, 1.25, 2.2, C_IN, "AXI4-S\nout", "{Q,I}\n+ tlast", fs=10)

    box(ax, 4.6, -0.45, 5.0, 1.0, C_CFG, "AXI4-Lite register file",
        "shadow → active on COMMIT (glitch-free beam switch)", fs=9.5)
    arrow(ax, 5.65, 0.55, 5.65, 1.9, color=C_CFG)
    ax.annotate("", xy=(3.1, 1.9), xytext=(4.6, 0.05),
                arrowprops=dict(arrowstyle="-|>", color=C_CFG, lw=1.3, connectionstyle="angle,angleA=180,angleB=90"))
    ax.annotate("", xy=(11.0, 3.35), xytext=(9.6, 0.05),
                arrowprops=dict(arrowstyle="-|>", color=C_CFG, lw=1.3, connectionstyle="angle,angleA=0,angleB=-90"))
    ax.text(3.0, 1.25, "delays d_k", color=C_CFG, fontsize=7.5, ha="right")
    ax.text(5.75, 1.25, "weights w_k", color=C_CFG, fontsize=7.5, ha="left")
    ax.text(11.1, 1.25, "out_shift s", color=C_CFG, fontsize=7.5, ha="left")

    ax.annotate("", xy=(0.9, 1.5), xytext=(13.05, 3.35),
                arrowprops=dict(arrowstyle="-|>", color=MUTED, lw=1, ls="--",
                                connectionstyle="angle,angleA=-90,angleB=0,rad=0"))
    ax.text(12.9, 2.2, "credit-based\ns_axis_tready", color=MUTED, fontsize=7.5, ha="right")

    ax.text(0.2, 7.05, "y[n] = sat( round( 2^-(15+s) · Σ_k  w_k · x_k[n − d_k] ) )",
            color=FG, fontsize=12, family="DejaVu Sans Mono")

    for ext in ("png",):
        fig.savefig(OUT / f"architecture.{ext}", facecolor=BG, bbox_inches="tight", dpi=160)
    plt.close(fig)

if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    main()
    print(f"Diagram written to {OUT}")
