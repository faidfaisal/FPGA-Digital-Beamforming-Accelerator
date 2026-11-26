# Design notes: FPGA Digital Beamforming Engine

## 1. Signal model

A uniform linear array (ULA) of `N` elements with spacing `d` receives a narrowband plane wave from angle θ. Element `k` sees the same signal with a phase offset:

```
x_k[n] = s[n] · exp(j·2π·k·(d/λ)·sin θ) + noise
```

The conventional (Bartlett) beamformer applies the conjugate steering vector and sums:

```
y[n] = Σ_k w_k · x_k[n],     w_k = a_k · exp(−j·2π·k·(d/λ)·sin θ₀)
```

`a_k` is an amplitude taper (uniform, Hamming, Hann…) that trades main-lobe width for sidelobe level. When θ = θ₀ all terms add in phase, which gives N× amplitude gain and roughly a 10·log₁₀N SNR gain against uncorrelated noise.

For **wideband** signals a single phase per channel is only correct at one frequency. The core therefore also provides an integer **true-time delay** `d_k` per channel, so a pulse that reaches element `k` `τ_k` samples late can be realigned with `d_k = max(τ) − τ_k`. Coarse delay and fine phase can be combined freely.

## 2. Datapath

### 2.1 Delay line (`bf_delay_line`)

* Shift register of `MAX_DELAY` entries per I/Q bit, with no reset, written only on accepted samples.
* Variable read tap: `x[n−d] = (d == 0) ? x[n] : sr[d−1]`.
* Vivado maps each 32-tap column to one `SRLC32E`, which costs **1 LUT per bit per 32 taps** instead of 32 flip-flops.
* SRLs initialize to zero at configuration. The golden model assumes zeros before the first sample.

### 2.2 Complex multiplier (`bf_cmult`)

```
p_re = a_re·b_re − a_im·b_im
p_im = a_re·b_im + a_im·b_re
```

The four products are registered in three stages (input → product → sum). This matches the DSP48E1/E2 `AREG/BREG → MREG → PREG` structure, so each multiply and its post-adder fit in one slice with no fabric logic. The output is full precision (`16 + 16 + 1 = 33` bits).

A 3-multiplier (Gauss) form would save one DSP per channel but adds pre-adders and a longer pipeline. With DSPs not being the limiting resource for small arrays, the 4-multiplier form was chosen for its simplicity and timing.

### 2.3 Adder tree (`bf_adder_tree`)

* Binary tree, `log₂N` registered levels, one bit of growth per level, so it cannot overflow.
* Inputs are zero-padded to the next power of two, so any `N_CH` works.
* Separate trees for I and Q.

### 2.4 Rounding and saturation (`bf_round_sat`)

```
s = 15 + OUT_SHIFT
y = clamp( (x + 2^(s−1)) >>> s ,  −32768, 32767 )
```

* Round-half-up (add half an LSB, then arithmetic shift).
* `OUT_SHIFT = log₂N` gives unity gain in the look direction.
* A per-sample saturation flag drives the `SAT_COUNT` register so software can detect clipping and raise `OUT_SHIFT`.
* Practical range: `OUT_SHIFT ≤ 20`.

## 3. Control plane (`bf_axil_regs`)

* Standard AXI4-Lite slave with byte strobes. AW and W are accepted together, and one read is outstanding at a time.
* **Shadow / active** register sets: software can rewrite every weight and delay while the beam is running, then write `CTRL.COMMIT`. All active registers update on the same clock edge.
* Delays larger than `MAX_DELAY−1` are clamped.

## 4. Flow control

The usual approach of stalling the whole pipeline with `ce = !m_valid || m_ready` has two problems at 250 MHz:

1. `m_axis_tready → s_axis_tready` becomes a combinational path through the core.
2. `ce` fans out to every pipeline register and SRL (thousands of loads).

Instead the pipeline is **free running**, and its output goes into a 32-entry FWFT FIFO. A credit counter tracks samples that have been accepted but not yet read out:

```
credits_next = credits + in_fire − out_fire
s_axis_tready <= (credits_next < FIFO_DEPTH)      // registered
```

Because every in-flight sample is guaranteed a FIFO slot, the FIFO can never overflow (the testbench asserts this). When the sink is always ready, the steady-state credit count is about the pipeline latency, well below 32, so throughput is one sample per clock.

## 5. Latency

| Block | Clocks |
|---|:---:|
| Delay line | 1 |
| Complex multiply | 3 |
| Adder tree | ⌈log₂N⌉ |
| Round / saturate | 2 |
| Output FIFO | 1 |
| **Total** | **7 + ⌈log₂N⌉** (10 for N = 8) |

## 6. Verification strategy

1. **Golden model** (`model/beamformer_model.py`): pure-integer NumPy model of every RTL stage. It is unit-tested against a floating-point reference (within ±0.5 LSB) and against beamforming theory (peak location, coherent gain).
2. **Directed + random vectors** (`model/gen_vectors.py`): six scenarios covering steering, interference rejection, true-time delay, saturation and random stress.
3. **Self-checking testbench** (`tb/tb_beamformer.sv`): AXI4-Lite BFM, AXI4-Stream driver with random bubbles, random sink back-pressure, a bit-exact scoreboard, a protocol stability checker, and latency, throughput and saturation-counter checks.
4. **CI** (`.github/workflows/ci.yml`): model tests, Verilator lint and the full regression on every push.

## 7. Scaling

| Parameter | Effect |
|---|---|
| `N_CH` | DSPs = 4·N; adder tree depth = ⌈log₂N⌉; input bus = 32·N bits |
| `MAX_DELAY` | SRLs per channel = 32 · ⌈MAX_DELAY/32⌉ |
| `DATA_W` | Product width = DATA_W + 17; DSP48E1 supports up to 25×18 |
