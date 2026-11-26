from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np

from beamformer_model import (
    TestCase, plane_wave, quantize_signal, quantize_weights, steering_weights,
)

def build_suite(n_ch: int, max_delay: int, n: int, seed: int = 2026) -> list[TestCase]:
    rng = np.random.default_rng(seed)
    shift = int(np.log2(n_ch))
    cases: list[TestCase] = []

    def noise(scale):
        return scale * (rng.standard_normal((n, n_ch)) + 1j * rng.standard_normal((n, n_ch))) / np.sqrt(2)

    x = plane_wave(n, n_ch, 0.0, 0.031, 0.6, rng=rng) + noise(0.02)
    wr, wi = quantize_weights(steering_weights(n_ch, 0.0, "uniform"))
    cases.append(TestCase("broadside_uniform",
                          "Tone from 0 deg, uniform weights steered to 0 deg",
                          *quantize_signal(x), wr, wi, np.zeros(n_ch, int), shift))

    x = (plane_wave(n, n_ch, 30.0, 0.021, 0.45, rng=rng)
         + plane_wave(n, n_ch, -20.0, 0.073, 0.45, rng=rng) + noise(0.02))
    wr, wi = quantize_weights(steering_weights(n_ch, 30.0, "hamming"))
    cases.append(TestCase("steer_p30_hamming_interferer",
                          "Signal @ +30 deg, interferer @ -20 deg, Hamming beam steered to +30",
                          *quantize_signal(x), wr, wi, np.zeros(n_ch, int), shift))

    x = plane_wave(n, n_ch, 10.0, 0.05, 0.8, rng=rng) + noise(0.01)
    wr, wi = quantize_weights(steering_weights(n_ch, -45.0, "uniform"))
    cases.append(TestCase("steer_m45_offaxis",
                          "Signal @ +10 deg, beam steered to -45 deg (null/sidelobe region)",
                          *quantize_signal(x), wr, wi, np.zeros(n_ch, int), shift))

    tau = rng.integers(0, max_delay // 2, n_ch)
    pulse = np.zeros(n, complex)
    plen = min(64, n // 2)
    p0 = min(100, n // 4)
    t = np.arange(plen)
    pulse[p0:p0 + plen] = 0.7 * np.hanning(plen) * np.exp(1j * 2 * np.pi * (0.002 * t ** 2))
    x = np.zeros((n, n_ch), complex)
    for k in range(n_ch):
        x[tau[k]:, k] = pulse[: n - tau[k]]
    x += noise(0.01)
    dly = tau.max() - tau
    wr, wi = quantize_weights(np.ones(n_ch))
    cases.append(TestCase("true_time_delay_chirp",
                          "Wideband chirp with per-element integer delays, compensated by delay lines",
                          *quantize_signal(x), wr, wi, dly, shift))

    x = plane_wave(n, n_ch, 0.0, 0.01, 0.95, rng=rng)
    wr, wi = quantize_weights(steering_weights(n_ch, 0.0, "uniform"))
    cases.append(TestCase("saturation_fullscale",
                          "Full-scale coherent input with out_shift=0 -> exercises saturation",
                          *quantize_signal(x), wr, wi, np.zeros(n_ch, int), 0))

    xr = rng.integers(-32768, 32768, (n, n_ch))
    xi = rng.integers(-32768, 32768, (n, n_ch))
    wr = rng.integers(-32768, 32768, n_ch)
    wi = rng.integers(-32768, 32768, n_ch)
    cases.append(TestCase("random_stress",
                          "Uniform random data / weights / delays (bit-accuracy stress test)",
                          xr, xi, wr, wi, rng.integers(0, max_delay, n_ch), shift + 1))
    return cases

def main() -> None:
    ap = argparse.ArgumentParser(description="Generate beamformer regression vectors")
    ap.add_argument("--n-ch", type=int, default=8)
    ap.add_argument("--max-delay", type=int, default=32)
    ap.add_argument("--samples", type=int, default=1024)
    ap.add_argument("--out", type=Path, default=Path(__file__).resolve().parents[1] / "tests" / "vectors")
    args = ap.parse_args()

    for tc in build_suite(args.n_ch, args.max_delay, args.samples):
        tc.write(args.out)
        print(f"  {tc.name:<32s} {tc.n_samples:5d} samples  {int(tc.sat.sum()):5d} saturations")
    print(f"Vectors written to {args.out}")

if __name__ == "__main__":
    main()
