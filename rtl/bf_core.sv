module bf_core #(
  parameter int  N_CH      = 8,
  parameter int  DATA_W    = 16,
  parameter int  COEF_W    = 16,
  parameter int  MAX_DELAY = 32,
  parameter int  FRAC      = 15,
  localparam int DLY_W     = (MAX_DELAY > 1) ? $clog2(MAX_DELAY) : 1,
  localparam int TREE_LVLS = (N_CH > 1) ? $clog2(N_CH) : 0,
  localparam int PROD_W    = DATA_W + COEF_W + 1,
  localparam int SUM_W     = PROD_W + TREE_LVLS,
  localparam int LATENCY   = 1 + 3 + TREE_LVLS + 2
) (
  input  logic                                clk,
  input  logic                                rst_n,
  input  logic                                ce,

  input  logic                                in_valid,
  input  logic signed [N_CH-1:0][DATA_W-1:0]  in_re,
  input  logic signed [N_CH-1:0][DATA_W-1:0]  in_im,

  input  logic signed [N_CH-1:0][COEF_W-1:0]  w_re,
  input  logic signed [N_CH-1:0][COEF_W-1:0]  w_im,
  input  logic        [N_CH-1:0][DLY_W-1:0]   delay,
  input  logic        [5:0]                   out_shift,

  output logic                                out_valid,
  output logic signed [DATA_W-1:0]            out_re,
  output logic signed [DATA_W-1:0]            out_im,
  output logic                                out_sat
);

  logic signed [N_CH-1:0][DATA_W-1:0] dly_re, dly_im;
  logic signed [N_CH-1:0][PROD_W-1:0] prod_re, prod_im;
  logic        [N_CH-1:0]             dly_vld, prod_vld;

  for (genvar k = 0; k < N_CH; k++) begin : g_ch

    bf_delay_line #(
      .DATA_W    (DATA_W),
      .MAX_DELAY (MAX_DELAY)
    ) u_delay (
      .clk       (clk),
      .rst_n     (rst_n),
      .ce        (ce),
      .in_valid  (in_valid),
      .in_re     (in_re[k]),
      .in_im     (in_im[k]),
      .delay     (delay[k]),
      .out_valid (dly_vld[k]),
      .out_re    (dly_re[k]),
      .out_im    (dly_im[k])
    );

    bf_cmult #(
      .A_W       (DATA_W),
      .B_W       (COEF_W)
    ) u_cmult (
      .clk       (clk),
      .rst_n     (rst_n),
      .ce        (ce),
      .in_valid  (dly_vld[k]),
      .a_re      (dly_re[k]),
      .a_im      (dly_im[k]),
      .b_re      (w_re[k]),
      .b_im      (w_im[k]),
      .out_valid (prod_vld[k]),
      .p_re      (prod_re[k]),
      .p_im      (prod_im[k])
    );
  end

  logic signed [SUM_W-1:0] sum_re, sum_im;
  logic                    sum_vld_re, sum_vld_im;

  bf_adder_tree #(.N(N_CH), .IN_W(PROD_W)) u_tree_re (
    .clk (clk), .rst_n (rst_n), .ce (ce),
    .in_valid (prod_vld[0]), .din (prod_re),
    .out_valid (sum_vld_re), .dout (sum_re)
  );

  bf_adder_tree #(.N(N_CH), .IN_W(PROD_W)) u_tree_im (
    .clk (clk), .rst_n (rst_n), .ce (ce),
    .in_valid (prod_vld[0]), .din (prod_im),
    .out_valid (sum_vld_im), .dout (sum_im)
  );

  logic sat_re, sat_im, vld_im_unused;

  bf_round_sat #(.IN_W(SUM_W), .OUT_W(DATA_W), .FRAC(FRAC)) u_rs_re (
    .clk (clk), .rst_n (rst_n), .ce (ce),
    .in_valid (sum_vld_re), .shift (out_shift), .din (sum_re),
    .out_valid (out_valid), .dout (out_re), .sat (sat_re)
  );

  bf_round_sat #(.IN_W(SUM_W), .OUT_W(DATA_W), .FRAC(FRAC)) u_rs_im (
    .clk (clk), .rst_n (rst_n), .ce (ce),
    .in_valid (sum_vld_im), .shift (out_shift), .din (sum_im),
    .out_valid (vld_im_unused), .dout (out_im), .sat (sat_im)
  );

  assign out_sat = sat_re | sat_im;

endmodule : bf_core
