import sys
from pathlib import Path

import numpy as np
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "model"))

from beamformer_model import (
    DATA_MAX, DATA_MIN, TestCase, array_factor, beamform_fixed, beamform_float,
    delay_channels, latency, plane_wave, quantize_signal, quantize_weights,
    round_sat, steering_weights,
)
from gen_vectors import build_suite

N_CH = 8

def test_latency():
    assert latency(8) == 10
    assert latency(16) == 11
    assert latency(5) == 10

def test_round_half_up_and_saturation():
    s = 1 << 15
    x = np.array([s // 2, -s // 2, s // 2 - 1, -(s // 2) - 1, 10**12, -10**12], dtype=np.int64)
    y, sat = round_sat(x, 0)
    assert list(y) == [1, 0, 0, -1, DATA_MAX, DATA_MIN]
    assert list(sat) == [False, False, False, False, True, True]

def test_delay_line():
    x = np.arange(1, 11, dtype=np.int64).reshape(-1, 1).repeat(3, axis=1)
    y = delay_channels(x, np.array([0, 1, 4]))
    assert list(y[:, 0]) == list(range(1, 11))
    assert list(y[:, 1]) == [0] + list(range(1, 10))
    assert list(y[:, 2]) == [0, 0, 0, 0] + list(range(1, 7))

@pytest.mark.parametrize("look", [-60, -30, 0, 15, 45])
def test_peak_in_look_direction(look):
    w = steering_weights(N_CH, look, "hamming")
    ang = np.linspace(-90, 90, 3601)
    af = array_factor(w, ang)
    assert abs(ang[np.argmax(af)] - look) < 0.2

def test_fixed_matches_float_within_one_lsb():
    rng = np.random.default_rng(0)
    x = plane_wave(2048, N_CH, 25, 0.02, 0.5, rng=rng)
    xr, xi = quantize_signal(x)
    w = steering_weights(N_CH, 25, "uniform")
    wr, wi = quantize_weights(w)
    d = rng.integers(0, 16, N_CH)

    yr, yi, sat = beamform_fixed(xr, xi, wr, wi, d, 3)
    ref = beamform_float((xr + 1j * xi).astype(complex), (wr + 1j * wi) / 2**15, d) / 8
    assert not sat.any()
    assert np.max(np.abs(yr - ref.real)) <= 0.5 + 1e-9
    assert np.max(np.abs(yi - ref.imag)) <= 0.5 + 1e-9

def test_coherent_gain():
    x = plane_wave(512, N_CH, -20, 0.01, 0.1)
    xr, xi = quantize_signal(x)
    wr, wi = quantize_weights(steering_weights(N_CH, -20, "uniform"))
    yr, yi, _ = beamform_fixed(xr, xi, wr, wi, np.zeros(N_CH, int), 0)
    mag_in = np.mean(np.abs(xr[:, 0] + 1j * xi[:, 0]))
    mag_out = np.mean(np.abs(yr + 1j * yi))
    assert mag_out / mag_in == pytest.approx(N_CH, rel=0.01)

def _parse_case(dirpath: Path, n_ch: int):
    cfg = (dirpath / "config.txt").read_text().split("\n")
    n, nsat, nw = map(int, cfg[0].split())
    stim = [int(l, 16) for l in (dirpath / "stim.hex").read_text().split()]
    exp = [int(l, 16) for l in (dirpath / "expected.hex").read_text().split()]
    assert len(stim) == len(exp) == n
    return n, nsat, nw, stim, exp

def test_vector_files_roundtrip(tmp_path):
    for tc in build_suite(N_CH, 32, 128):
        tc.write(tmp_path)
        n, nsat, nw, stim, exp = _parse_case(tmp_path / tc.name, N_CH)
        assert nsat == int(tc.sat.sum())
        assert nw == len(tc.register_writes())

        def s16(v):
            return v - (1 << 16) if v & 0x8000 else v

        xr = np.array([[s16((w >> (32 * k)) & 0xFFFF) for k in range(N_CH)] for w in stim])
        xi = np.array([[s16((w >> (32 * k + 16)) & 0xFFFF) for k in range(N_CH)] for w in stim])
        assert np.array_equal(xr, tc.x_re) and np.array_equal(xi, tc.x_im)
        assert [s16(e & 0xFFFF) for e in exp] == list(tc.y_re)
        assert [s16(e >> 16) for e in exp] == list(tc.y_im)

def test_saturation_case_saturates():
    suite = {tc.name: tc for tc in build_suite(N_CH, 32, 128)}
    assert suite["saturation_fullscale"].sat.any()
    assert not suite["broadside_uniform"].sat.any()
    assert isinstance(suite["random_stress"], TestCase)
