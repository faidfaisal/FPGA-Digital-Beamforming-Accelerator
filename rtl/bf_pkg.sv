`ifndef BF_PKG_SV
`define BF_PKG_SV

package bf_pkg;

  localparam logic [11:0] REG_CTRL      = 12'h000;
  localparam logic [11:0] REG_INFO      = 12'h004;
  localparam logic [11:0] REG_OUT_SHIFT = 12'h008;
  localparam logic [11:0] REG_SAT_COUNT = 12'h00C;
  localparam logic [11:0] REG_LATENCY   = 12'h010;
  localparam logic [11:0] REG_CH_BASE   = 12'h040;
  localparam int          CH_STRIDE     = 8;

  localparam logic [7:0]  INFO_MAGIC    = 8'hBF;

  localparam int          WEIGHT_FRAC   = 15;

endpackage : bf_pkg

`endif
