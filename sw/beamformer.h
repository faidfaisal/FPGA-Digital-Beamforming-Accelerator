#ifndef BEAMFORMER_H
#define BEAMFORMER_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define BF_REG_CTRL       0x000u
#define BF_REG_INFO       0x004u
#define BF_REG_OUT_SHIFT  0x008u
#define BF_REG_SAT_COUNT  0x00Cu
#define BF_REG_LATENCY    0x010u
#define BF_REG_CH_BASE    0x040u
#define BF_CH_STRIDE      0x008u

#define BF_CTRL_COMMIT    (1u << 0)
#define BF_CTRL_CLR_SAT   (1u << 1)
#define BF_INFO_MAGIC     0xBFu

typedef enum {
    BF_TAPER_UNIFORM = 0,
    BF_TAPER_HAMMING,
    BF_TAPER_HANN
} bf_taper_t;

typedef struct {
    volatile uint32_t *base;
    unsigned           n_ch;
    unsigned           max_delay;
    unsigned           latency;
} bf_dev_t;

int      bf_init(bf_dev_t *dev);

void     bf_set_weight_q15(bf_dev_t *dev, unsigned ch, int16_t w_re, int16_t w_im);
void     bf_set_weight(bf_dev_t *dev, unsigned ch, double re, double im);
void     bf_set_delay(bf_dev_t *dev, unsigned ch, unsigned samples);
void     bf_set_out_shift(bf_dev_t *dev, unsigned shift);

void     bf_steer_ula(bf_dev_t *dev, double theta_deg, double spacing_wl, bf_taper_t taper);

void     bf_commit(bf_dev_t *dev);

uint32_t bf_sat_count(bf_dev_t *dev);
void     bf_clear_sat(bf_dev_t *dev);

#ifdef __cplusplus
}
#endif

#endif
