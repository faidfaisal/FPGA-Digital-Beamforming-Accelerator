from __future__ import annotations

from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from beamformer_model import (
    array_factor, beamform_fixed, plane_wave, quantize_signal,
    quantize_weights, steering_weights,
)

OUT = Path(__file__).resolve().parents[1] / "docs" / "img"
N_CH = 8

ACCENT = "#7C3AED"
ACCENT2 = "#06B6D4"
ACCENT3 = "#F59E0B"
GREY = "#6B7280"

plt.rcParams.update({
    "figure.dpi": 150,
    "font.family": "DejaVu Sans",
    "font.size": 10,
    "axes.spines.top": False,
    "axes.spines.right": False,
    "axes.grid": True,
    "grid.alpha": 0.25,
    "axes.titleweight": "bold",
    "axes.titlesize": 12,
    "legend.frameon": True,
    "legend.framealpha": 0.92,
    "legend.edgecolor": "none",
})

def db(x, floor=-60):
    x = np.asarray(x, float)
    return np.maximum(20 * np.log10(np.maximum(x / x.max(), 1e-12)), floor)

def fig_beam_pattern():
    ang = np.linspace(-90, 90, 1441)
    fig, ax = plt.subplots(figsize=(8, 4))
    for kind, col in (("uniform", ACCENT2), ("hamming", ACCENT)):
        w = steering_weights(N_CH, 30, kind)
        wr, wi = quantize_weights(w)
        af = array_factor((wr + 1j * wi).astype(complex), ang)
        ax.plot(ang, db(af), color=col, lw=2, label=f"{kind.capitalize()} taper (Q1.15 weights)")
    ax.axvline(30, color=GREY, ls="--", lw=1)
    ax.text(31.5, -57, "look direction +30°", color=GREY, fontsize=9)
    ax.set(xlim=(-90, 90), ylim=(-60, 3), xlabel="Angle (deg)", ylabel="Normalized gain (dB)",
           title=f"{N_CH}-element ULA beam pattern steered to +30°")
    ax.legend(loc="lower left")
    fig.tight_layout()
    fig.savefig(OUT / "beam_pattern.png", bbox_inches="tight")
    plt.close(fig)

def fig_polar_sweep():
    ang = np.linspace(-90, 90, 1441)
    fig = plt.figure(figsize=(7, 4.4))
    ax = fig.add_subplot(projection="polar")
    cmap = plt.get_cmap("cool")
    looks = [-60, -30, 0, 30, 60]
    for i, t in enumerate(looks):
        wr, wi = quantize_weights(steering_weights(N_CH, t, "hamming"))
        af = array_factor((wr + 1j * wi).astype(complex), ang)
        ax.plot(np.deg2rad(ang), db(af, -40) + 40, color=cmap(i / (len(looks) - 1)), lw=2,
                label=f"{t:+d}°")
    ax.set_thetamin(-90)
    ax.set_thetamax(90)
    ax.set_theta_zero_location("N")
    ax.set_theta_direction(-1)
    ax.set_rticks([10, 20, 30, 40])
    ax.set_yticklabels(["-30", "-20", "-10", "0 dB"], fontsize=8)
    ax.set_title("Electronic beam steering (Hamming, Q1.15)", pad=12)
    ax.legend(loc="lower left", bbox_to_anchor=(-0.08, -0.05), ncol=5, fontsize=8)
    fig.tight_layout()
    fig.savefig(OUT / "polar_steering.png", bbox_inches="tight")
    plt.close(fig)

def fig_fixed_vs_float():
    rng = np.random.default_rng(7)
    look = 30
    w = steering_weights(N_CH, look, "hamming")
    wr, wi = quantize_weights(w)
    shift = 3
    sweep = np.linspace(-90, 90, 181)
    p_fix = []
    for t in sweep:
        x = plane_wave(512, N_CH, t, 0.03, 0.9, rng=rng)
        xr, xi = quantize_signal(x)
        yr, yi, _ = beamform_fixed(xr, xi, wr, wi, np.zeros(N_CH, int), shift)
        p_fix.append(np.sqrt(np.mean(yr.astype(float) ** 2 + yi.astype(float) ** 2)))
    ang = np.linspace(-90, 90, 1441)
    af = array_factor(w, ang)

    fig, ax = plt.subplots(figsize=(8, 4))
    ax.plot(ang, db(af), color=GREY, lw=1.5, label="Floating-point theory")
    ax.plot(sweep, db(p_fix), "o", ms=3.5, color=ACCENT, label="Bit-accurate fixed-point model (= RTL)")
    ax.set(xlim=(-90, 90), ylim=(-60, 3), xlabel="Signal arrival angle (deg)",
           ylabel="Output power (dB, normalized)",
           title="Hardware arithmetic matches theory down to the sidelobe floor")
    ax.legend(loc="upper left")
    fig.tight_layout()
    fig.savefig(OUT / "fixed_vs_float.png", bbox_inches="tight")
    plt.close(fig)

def fig_ttd():
    rng = np.random.default_rng(3)
    n = 320
    tau = np.array([0, 3, 6, 9, 12, 15, 18, 21])
    t = np.arange(64)
    pulse = np.zeros(n, complex)
    pulse[100:164] = 0.7 * np.hanning(64) * np.exp(1j * 2 * np.pi * 0.002 * t ** 2)
    x = np.zeros((n, N_CH), complex)
    for k in range(N_CH):
        x[tau[k]:, k] = pulse[: n - tau[k]]
    x += 0.05 * (rng.standard_normal((n, N_CH)) + 1j * rng.standard_normal((n, N_CH)))
    xr, xi = quantize_signal(x)
    wr, wi = quantize_weights(np.ones(N_CH))
    dly = tau.max() - tau
    yr_al, _, _ = beamform_fixed(xr, xi, wr, wi, dly, 3)
    yr_no, _, _ = beamform_fixed(xr, xi, wr, wi, np.zeros(N_CH, int), 3)

    fig, axs = plt.subplots(1, 2, figsize=(10, 4), gridspec_kw={"width_ratios": [1.1, 1]})
    for k in range(N_CH):
        axs[0].plot(xr[:, k] / 32767 + 1.6 * k, color=plt.get_cmap("cool")(k / 7), lw=1)
    axs[0].set(title="Per-element input (I), staggered arrival", xlabel="Sample",
               yticks=1.6 * np.arange(N_CH), yticklabels=[f"ch{k}" for k in range(N_CH)],
               xlim=(60, 240))
    axs[0].grid(False)
    axs[1].plot(yr_no / 32767, color=GREY, lw=1.2, label="Phase-only (no delay comp.)")
    axs[1].plot(yr_al / 32767, color=ACCENT, lw=1.6, label="With programmable delay lines")
    axs[1].set(title="Beamformer output (I)", xlabel="Sample", ylabel="Amplitude (FS)", xlim=(60, 240))
    axs[1].legend(loc="upper right", fontsize=8)
    fig.tight_layout()
    fig.savefig(OUT / "true_time_delay.png", bbox_inches="tight")
    plt.close(fig)

def fig_snr():
    rng = np.random.default_rng(11)
    n = 4096
    sig = plane_wave(n, N_CH, 20, 0.0123, 0.08, rng=rng)
    nz = 0.08 * (rng.standard_normal((n, N_CH)) + 1j * rng.standard_normal((n, N_CH))) / np.sqrt(2)
    xr, xi = quantize_signal(sig + nz)
    wr, wi = quantize_weights(steering_weights(N_CH, 20, "uniform"))
    yr, yi, _ = beamform_fixed(xr, xi, wr, wi, np.zeros(N_CH, int), 3)
    y = yr + 1j * yi
    x0 = xr[:, 0] + 1j * xi[:, 0]
    win = np.hanning(n)

    def spec(v):
        s = np.fft.fftshift(np.abs(np.fft.fft(v * win)))
        return 20 * np.log10(s / s.max() + 1e-12)

    f = np.fft.fftshift(np.fft.fftfreq(n))
    fig, ax = plt.subplots(figsize=(8, 3.6))
    ax.plot(f, spec(x0), color=GREY, lw=0.8, label="Single element")
    ax.plot(f, spec(y), color=ACCENT, lw=0.8, label=f"{N_CH}-ch beamformer output")
    ax.set(xlim=(-0.5, 0.5), ylim=(-80, 3), xlabel="Normalized frequency (cycles/sample)",
           ylabel="dB (normalized)",
           title=f"Coherent combining lowers the noise floor (~10·log10({N_CH}) ≈ {10*np.log10(N_CH):.1f} dB)")
    ax.legend(loc="lower left")
    fig.tight_layout()
    fig.savefig(OUT / "array_gain_spectrum.png", bbox_inches="tight")
    plt.close(fig)

if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    fig_beam_pattern()
    fig_polar_sweep()
    fig_fixed_vs_float()
    fig_ttd()
    fig_snr()
    print(f"Figures written to {OUT}")
