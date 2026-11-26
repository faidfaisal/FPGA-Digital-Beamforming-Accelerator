#include "beamformer.h"

#include <math.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

static inline void wr32(bf_dev_t *d, uint32_t off, uint32_t v) { d->base[off >> 2] = v; }
static inline uint32_t rd32(bf_dev_t *d, uint32_t off) { return d->base[off >> 2]; }

static int16_t to_q15(double x)
{
    double s = x * 32768.0;
    s = (s >= 0.0) ? s + 0.5 : s - 0.5;
    if (s >  32767.0) s =  32767.0;
    if (s < -32768.0) s = -32768.0;
    return (int16_t)s;
}

int bf_init(bf_dev_t *dev)
{
    uint32_t info = rd32(dev, BF_REG_INFO);
    if ((info >> 24) != BF_INFO_MAGIC)
        return -1;
    dev->n_ch      = (info >> 16) & 0xFFu;
    dev->max_delay = info & 0xFFFFu;
    dev->latency   = rd32(dev, BF_REG_LATENCY) & 0xFFu;
    return 0;
}

void bf_set_weight_q15(bf_dev_t *dev, unsigned ch, int16_t w_re, int16_t w_im)
{
    uint32_t v = ((uint32_t)(uint16_t)w_im << 16) | (uint16_t)w_re;
    wr32(dev, BF_REG_CH_BASE + BF_CH_STRIDE * ch, v);
}

void bf_set_weight(bf_dev_t *dev, unsigned ch, double re, double im)
{
    bf_set_weight_q15(dev, ch, to_q15(re), to_q15(im));
}

void bf_set_delay(bf_dev_t *dev, unsigned ch, unsigned samples)
{
    wr32(dev, BF_REG_CH_BASE + BF_CH_STRIDE * ch + 4u, samples & 0xFFFFu);
}

void bf_set_out_shift(bf_dev_t *dev, unsigned shift)
{
    wr32(dev, BF_REG_OUT_SHIFT, shift & 0x3Fu);
}

static double taper_coef(bf_taper_t t, unsigned k, unsigned n)
{
    if (n < 2) return 1.0;
    switch (t) {
    case BF_TAPER_HAMMING: return 0.54 - 0.46 * cos(2.0 * M_PI * k / (n - 1));
    case BF_TAPER_HANN:    return 0.5  - 0.5  * cos(2.0 * M_PI * (k + 1) / (n + 1));
    default:               return 1.0;
    }
}

void bf_steer_ula(bf_dev_t *dev, double theta_deg, double spacing_wl, bf_taper_t taper)
{
    const double s = sin(theta_deg * M_PI / 180.0);
    double peak = 0.0;
    for (unsigned k = 0; k < dev->n_ch; k++) {
        double a = taper_coef(taper, k, dev->n_ch);
        if (a > peak) peak = a;
    }
    for (unsigned k = 0; k < dev->n_ch; k++) {
        double a   = taper_coef(taper, k, dev->n_ch) / peak;
        double phi = -2.0 * M_PI * k * spacing_wl * s;
        bf_set_weight(dev, k, a * cos(phi), a * sin(phi));
        bf_set_delay(dev, k, 0);
    }

    unsigned sh = 0;
    while ((1u << sh) < dev->n_ch) sh++;
    bf_set_out_shift(dev, sh);
}

void bf_commit(bf_dev_t *dev)       { wr32(dev, BF_REG_CTRL, BF_CTRL_COMMIT); }
uint32_t bf_sat_count(bf_dev_t *dev) { return rd32(dev, BF_REG_SAT_COUNT); }
void bf_clear_sat(bf_dev_t *dev)     { wr32(dev, BF_REG_CTRL, BF_CTRL_CLR_SAT); }
