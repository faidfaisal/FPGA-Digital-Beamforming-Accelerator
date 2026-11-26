from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np

DATA_W = 16
COEF_W = 16
WEIGHT_FRAC = 15
DATA_MAX = (1 << (DATA_W - 1)) - 1
DATA_MIN = -(1 << (DATA_W - 1))
COEF_MAX = (1 << (COEF_W - 1)) - 1
COEF_MIN = -(1 << (COEF_W - 1))

REG_CTRL = 0x000
REG_INFO = 0x004
REG_OUT_SHIFT = 0x008
REG_SAT_COUNT = 0x00C
REG_LATENCY = 0x010
REG_CH_BASE = 0x040
CH_STRIDE = 8

def latency(n_ch: int) -> int:
    levels = int(np.ceil(np.log2(n_ch))) if n_ch > 1 else 0
    return 1 + 3 + levels + 2 + 1

def steering_vector(n_ch: int, theta_deg: float, spacing_wl: float = 0.5) -> np.ndarray:
    k = np.arange(n_ch)
    return np.exp(1j * 2 * np.pi * k * spacing_wl * np.sin(np.deg2rad(theta_deg)))

def taper(n_ch: int, kind: str = "uniform") -> np.ndarray:
    kind = kind.lower()
    if kind == "uniform":
        return np.ones(n_ch)
    if kind == "hamming":
        return np.hamming(n_ch)
    if kind == "hann":
        return np.hanning(n_ch + 2)[1:-1]
    if kind == "blackman":
        return np.blackman(n_ch + 2)[1:-1]
    raise ValueError(f"unknown taper '{kind}'")

def steering_weights(n_ch: int, theta_deg: float, kind: str = "uniform",
                     spacing_wl: float = 0.5) -> np.ndarray:
    w = np.conj(steering_vector(n_ch, theta_deg, spacing_wl)) * taper(n_ch, kind)
    return w / np.max(np.abs(w))

def quantize_weights(w: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    scale = 1 << WEIGHT_FRAC
    wr = np.clip(np.round(w.real * scale), COEF_MIN, COEF_MAX).astype(np.int64)
    wi = np.clip(np.round(w.imag * scale), COEF_MIN, COEF_MAX).astype(np.int64)
    return wr, wi

def array_factor(w: np.ndarray, angles_deg: np.ndarray, spacing_wl: float = 0.5) -> np.ndarray:
    a = np.stack([steering_vector(len(w), t, spacing_wl) for t in angles_deg])
    return np.abs(a @ w)

def round_sat(x: np.ndarray, out_shift: int) -> tuple[np.ndarray, np.ndarray]:
    s = WEIGHT_FRAC + out_shift
    y = (x + (1 << (s - 1))) >> s
    sat = (y > DATA_MAX) | (y < DATA_MIN)
    return np.clip(y, DATA_MIN, DATA_MAX), sat

def delay_channels(x: np.ndarray, delays: np.ndarray) -> np.ndarray:
    y = np.zeros_like(x)
    n = x.shape[0]
    for k, d in enumerate(delays):
        d = int(d)
        if d < n:
            y[d:, k] = x[: n - d, k]
    return y

def beamform_fixed(x_re: np.ndarray, x_im: np.ndarray,
                   w_re: np.ndarray, w_im: np.ndarray,
                   delays: np.ndarray, out_shift: int):
    xr = delay_channels(x_re.astype(np.int64), delays)
    xi = delay_channels(x_im.astype(np.int64), delays)
    wr = w_re.astype(np.int64)
    wi = w_im.astype(np.int64)

    p_re = xr * wr - xi * wi
    p_im = xr * wi + xi * wr

    s_re = p_re.sum(axis=1)
    s_im = p_im.sum(axis=1)

    y_re, sat_re = round_sat(s_re, out_shift)
    y_im, sat_im = round_sat(s_im, out_shift)
    return y_re, y_im, sat_re | sat_im

def beamform_float(x: np.ndarray, w: np.ndarray, delays: np.ndarray) -> np.ndarray:
    xd = np.zeros_like(x)
    for k, d in enumerate(delays):
        xd[int(d):, k] = x[: x.shape[0] - int(d), k]
    return xd @ w

def plane_wave(n_samples: int, n_ch: int, theta_deg: float, freq: float,
               amplitude: float = 1.0, spacing_wl: float = 0.5,
               rng: np.random.Generator | None = None) -> np.ndarray:
    n = np.arange(n_samples)[:, None]
    phi0 = rng.uniform(0, 2 * np.pi) if rng is not None else 0.0
    a = steering_vector(n_ch, theta_deg, spacing_wl)[None, :]
    return amplitude * np.exp(1j * (2 * np.pi * freq * n + phi0)) * a

def quantize_signal(x: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    scale = DATA_MAX
    xr = np.clip(np.round(x.real * scale), DATA_MIN, DATA_MAX).astype(np.int64)
    xi = np.clip(np.round(x.imag * scale), DATA_MIN, DATA_MAX).astype(np.int64)
    return xr, xi

@dataclass
class TestCase:
    __test__ = False
    name: str
    description: str
    x_re: np.ndarray
    x_im: np.ndarray
    w_re: np.ndarray
    w_im: np.ndarray
    delays: np.ndarray
    out_shift: int
    y_re: np.ndarray = field(init=False)
    y_im: np.ndarray = field(init=False)
    sat: np.ndarray = field(init=False)

    def __post_init__(self):
        self.y_re, self.y_im, self.sat = beamform_fixed(
            self.x_re, self.x_im, self.w_re, self.w_im, self.delays, self.out_shift)

    @property
    def n_ch(self) -> int:
        return self.x_re.shape[1]

    @property
    def n_samples(self) -> int:
        return self.x_re.shape[0]

    def register_writes(self) -> list[tuple[int, int]]:
        writes = [(REG_OUT_SHIFT, self.out_shift)]
        for k in range(self.n_ch):
            wr = int(self.w_re[k]) & 0xFFFF
            wi = int(self.w_im[k]) & 0xFFFF
            writes.append((REG_CH_BASE + CH_STRIDE * k, (wi << 16) | wr))
            writes.append((REG_CH_BASE + CH_STRIDE * k + 4, int(self.delays[k])))
        writes.append((REG_CTRL, 0x3))
        return writes

    def write(self, out_dir) -> None:
        from pathlib import Path
        d = Path(out_dir) / self.name
        d.mkdir(parents=True, exist_ok=True)

        writes = self.register_writes()
        with open(d / "config.txt", "w") as f:
            f.write(f"{self.n_samples} {int(self.sat.sum())} {len(writes)}\n")
            for a, v in writes:
                f.write(f"{a:03x} {v:08x}\n")

        hexw = DATA_W // 4
        with open(d / "stim.hex", "w") as f:
            for n in range(self.n_samples):
                word = ""
                for k in reversed(range(self.n_ch)):
                    q = int(self.x_im[n, k]) & 0xFFFF
                    i = int(self.x_re[n, k]) & 0xFFFF
                    word += f"{q:0{hexw}x}{i:0{hexw}x}"
                f.write(word + "\n")

        with open(d / "expected.hex", "w") as f:
            for n in range(self.n_samples):
                q = int(self.y_im[n]) & 0xFFFF
                i = int(self.y_re[n]) & 0xFFFF
                f.write(f"{q:0{hexw}x}{i:0{hexw}x}\n")

        with open(d / "README.txt", "w") as f:
            f.write(f"{self.name}: {self.description}\n")
