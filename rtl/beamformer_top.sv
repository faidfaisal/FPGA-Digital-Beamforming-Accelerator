module beamformer_top
  import bf_pkg::*;
#(
  parameter int  N_CH      = 8,
  parameter int  DATA_W    = 16,
  parameter int  MAX_DELAY = 32,
  localparam int COEF_W    = 16,
  localparam int AXIL_AW   = 12,
  localparam int CORE_LAT  = 1 + 3 + ((N_CH > 1) ? $clog2(N_CH) : 0) + 2,
  localparam int LATENCY   = CORE_LAT + 1,
  localparam int FIFO_DEPTH = 32
) (
  input  logic                         clk,
  input  logic                         rst_n,

  input  logic [N_CH*2*DATA_W-1:0]     s_axis_tdata,
  input  logic                         s_axis_tvalid,
  input  logic                         s_axis_tlast,
  output logic                         s_axis_tready,

  output logic [2*DATA_W-1:0]          m_axis_tdata,
  output logic                         m_axis_tvalid,
  output logic                         m_axis_tlast,
  input  logic                         m_axis_tready,

  input  logic [AXIL_AW-1:0]           s_axil_awaddr,
  input  logic                         s_axil_awvalid,
  output logic                         s_axil_awready,
  input  logic [31:0]                  s_axil_wdata,
  input  logic [3:0]                   s_axil_wstrb,
  input  logic                         s_axil_wvalid,
  output logic                         s_axil_wready,
  output logic [1:0]                   s_axil_bresp,
  output logic                         s_axil_bvalid,
  input  logic                         s_axil_bready,
  input  logic [AXIL_AW-1:0]           s_axil_araddr,
  input  logic                         s_axil_arvalid,
  output logic                         s_axil_arready,
  output logic [31:0]                  s_axil_rdata,
  output logic [1:0]                   s_axil_rresp,
  output logic                         s_axil_rvalid,
  input  logic                         s_axil_rready
);

  localparam int DLY_W = (MAX_DELAY > 1) ? $clog2(MAX_DELAY) : 1;

  localparam int CW = $clog2(FIFO_DEPTH) + 1;

  logic          in_fire, out_fire;
  logic [CW-1:0] credits, credits_nxt;
  logic          s_ready_q;

  assign in_fire  = s_axis_tvalid && s_ready_q;
  assign out_fire = m_axis_tvalid && m_axis_tready;

  always_comb begin
    credits_nxt = credits;
    case ({in_fire, out_fire})
      2'b10:   credits_nxt = credits + 1'b1;
      2'b01:   credits_nxt = credits - 1'b1;
      default: credits_nxt = credits;
    endcase
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      credits   <= '0;
      s_ready_q <= 1'b0;
    end else begin
      credits   <= credits_nxt;

      s_ready_q <= (credits_nxt < CW'(FIFO_DEPTH));
    end
  end

  assign s_axis_tready = s_ready_q;

  logic signed [N_CH-1:0][DATA_W-1:0] in_re, in_im;

  always_comb begin
    for (int k = 0; k < N_CH; k++) begin
      in_re[k] = s_axis_tdata[k*2*DATA_W          +: DATA_W];
      in_im[k] = s_axis_tdata[k*2*DATA_W + DATA_W +: DATA_W];
    end
  end

  logic signed [N_CH-1:0][COEF_W-1:0] w_re, w_im;
  logic        [N_CH-1:0][DLY_W-1:0]  delay;
  logic        [5:0]                  out_shift;
  logic                               out_sat, out_valid;

  bf_axil_regs #(
    .N_CH      (N_CH),
    .MAX_DELAY (MAX_DELAY),
    .COEF_W    (COEF_W),
    .LATENCY   (LATENCY)
  ) u_regs (
    .clk            (clk),
    .rst_n          (rst_n),
    .s_axil_awaddr  (s_axil_awaddr),
    .s_axil_awvalid (s_axil_awvalid),
    .s_axil_awready (s_axil_awready),
    .s_axil_wdata   (s_axil_wdata),
    .s_axil_wstrb   (s_axil_wstrb),
    .s_axil_wvalid  (s_axil_wvalid),
    .s_axil_wready  (s_axil_wready),
    .s_axil_bresp   (s_axil_bresp),
    .s_axil_bvalid  (s_axil_bvalid),
    .s_axil_bready  (s_axil_bready),
    .s_axil_araddr  (s_axil_araddr),
    .s_axil_arvalid (s_axil_arvalid),
    .s_axil_arready (s_axil_arready),
    .s_axil_rdata   (s_axil_rdata),
    .s_axil_rresp   (s_axil_rresp),
    .s_axil_rvalid  (s_axil_rvalid),
    .s_axil_rready  (s_axil_rready),
    .w_re           (w_re),
    .w_im           (w_im),
    .delay          (delay),
    .out_shift      (out_shift),
    .sat_event      (out_sat && out_valid)
  );

  logic signed [DATA_W-1:0] out_re, out_im;

  bf_core #(
    .N_CH      (N_CH),
    .DATA_W    (DATA_W),
    .COEF_W    (COEF_W),
    .MAX_DELAY (MAX_DELAY),
    .FRAC      (WEIGHT_FRAC)
  ) u_core (
    .clk       (clk),
    .rst_n     (rst_n),
    .ce        (1'b1),
    .in_valid  (in_fire),
    .in_re     (in_re),
    .in_im     (in_im),
    .w_re      (w_re),
    .w_im      (w_im),
    .delay     (delay),
    .out_shift (out_shift),
    .out_valid (out_valid),
    .out_re    (out_re),
    .out_im    (out_im),
    .out_sat   (out_sat)
  );

  logic [CORE_LAT-1:0] last_q;

  always_ff @(posedge clk) begin
    if (!rst_n) last_q <= '0;
    else        last_q <= {last_q[CORE_LAT-2:0], in_fire & s_axis_tlast};
  end

  logic                fifo_overflow;
  logic [2*DATA_W:0]   fifo_rd_data;

  bf_out_fifo #(
    .WIDTH (2*DATA_W + 1),
    .DEPTH (FIFO_DEPTH)
  ) u_fifo (
    .clk      (clk),
    .rst_n    (rst_n),
    .wr_en    (out_valid),
    .wr_data  ({last_q[CORE_LAT-1], out_im, out_re}),
    .rd_valid (m_axis_tvalid),
    .rd_data  (fifo_rd_data),
    .rd_ready (m_axis_tready),
    .overflow (fifo_overflow)
  );

  assign m_axis_tdata = fifo_rd_data[2*DATA_W-1:0];
  assign m_axis_tlast = fifo_rd_data[2*DATA_W];

`ifndef SYNTHESIS

  always_ff @(posedge clk) begin
    if (rst_n && fifo_overflow) $error("beamformer_top: output FIFO overflow");
  end
`endif

endmodule : beamformer_top
