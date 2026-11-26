module bf_axil_regs
  import bf_pkg::*;
#(
  parameter int  N_CH      = 8,
  parameter int  MAX_DELAY = 32,
  parameter int  COEF_W    = 16,
  parameter int  LATENCY   = 8,
  localparam int DLY_W     = (MAX_DELAY > 1) ? $clog2(MAX_DELAY) : 1,
  localparam int ADDR_W    = 12
) (
  input  logic                         clk,
  input  logic                         rst_n,

  input  logic [ADDR_W-1:0]            s_axil_awaddr,
  input  logic                         s_axil_awvalid,
  output logic                         s_axil_awready,
  input  logic [31:0]                  s_axil_wdata,
  input  logic [3:0]                   s_axil_wstrb,
  input  logic                         s_axil_wvalid,
  output logic                         s_axil_wready,
  output logic [1:0]                   s_axil_bresp,
  output logic                         s_axil_bvalid,
  input  logic                         s_axil_bready,
  input  logic [ADDR_W-1:0]            s_axil_araddr,
  input  logic                         s_axil_arvalid,
  output logic                         s_axil_arready,
  output logic [31:0]                  s_axil_rdata,
  output logic [1:0]                   s_axil_rresp,
  output logic                         s_axil_rvalid,
  input  logic                         s_axil_rready,

  output logic signed [N_CH-1:0][COEF_W-1:0] w_re,
  output logic signed [N_CH-1:0][COEF_W-1:0] w_im,
  output logic        [N_CH-1:0][DLY_W-1:0]  delay,
  output logic        [5:0]                  out_shift,

  input  logic                         sat_event
);

  logic [N_CH-1:0][31:0] sh_weight;
  logic [N_CH-1:0][15:0] sh_delay;
  logic [5:0]            sh_shift;
  logic [31:0]           sat_count;

  logic              do_write;
  logic [ADDR_W-1:0] waddr;
  logic              commit_pulse, clr_sat_pulse;

  assign s_axil_awready = do_write;
  assign s_axil_wready  = do_write;
  assign s_axil_bresp   = 2'b00;
  assign do_write       = s_axil_awvalid && s_axil_wvalid && !s_axil_bvalid;
  assign waddr          = s_axil_awaddr;

  function automatic logic [31:0] apply_strb(input logic [31:0] old_v,
                                             input logic [31:0] new_v,
                                             input logic [3:0]  strb);
    logic [31:0] r;
    for (int b = 0; b < 4; b++) r[8*b +: 8] = strb[b] ? new_v[8*b +: 8] : old_v[8*b +: 8];
    return r;
  endfunction

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      s_axil_bvalid <= 1'b0;
      commit_pulse  <= 1'b0;
      clr_sat_pulse <= 1'b0;
      sh_shift      <= '0;
      for (int k = 0; k < N_CH; k++) begin
        sh_weight[k] <= {16'h0000, 16'h7FFF};
        sh_delay[k]  <= '0;
      end
    end else begin
      commit_pulse  <= 1'b0;
      clr_sat_pulse <= 1'b0;

      if (s_axil_bvalid && s_axil_bready) s_axil_bvalid <= 1'b0;

      if (do_write) begin
        s_axil_bvalid <= 1'b1;

        if (waddr == REG_CTRL) begin
          commit_pulse  <= s_axil_wstrb[0] & s_axil_wdata[0];
          clr_sat_pulse <= s_axil_wstrb[0] & s_axil_wdata[1];
        end else if (waddr == REG_OUT_SHIFT) begin
          if (s_axil_wstrb[0]) sh_shift <= s_axil_wdata[5:0];
        end else begin
          for (int k = 0; k < N_CH; k++) begin
            if (waddr == ADDR_W'(REG_CH_BASE + CH_STRIDE*k))
              sh_weight[k] <= apply_strb(sh_weight[k], s_axil_wdata, s_axil_wstrb);
            if (waddr == ADDR_W'(REG_CH_BASE + CH_STRIDE*k + 4))
              sh_delay[k]  <= 16'(apply_strb({16'h0, sh_delay[k]}, s_axil_wdata, s_axil_wstrb));
          end
        end
      end
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      out_shift <= '0;
      for (int k = 0; k < N_CH; k++) begin
        w_re[k]  <= COEF_W'(16'sh7FFF);
        w_im[k]  <= '0;
        delay[k] <= '0;
      end
    end else if (commit_pulse) begin
      out_shift <= sh_shift;
      for (int k = 0; k < N_CH; k++) begin
        w_re[k]  <= sh_weight[k][COEF_W-1:0];
        w_im[k]  <= sh_weight[k][16 +: COEF_W];

        delay[k] <= (sh_delay[k] > 16'(MAX_DELAY-1)) ? DLY_W'(MAX_DELAY-1)
                                                      : sh_delay[k][DLY_W-1:0];
      end
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n || clr_sat_pulse) sat_count <= '0;
    else if (sat_event && sat_count != '1) sat_count <= sat_count + 1'b1;
  end

  logic [31:0] rdata_d;

  always_comb begin
    rdata_d = 32'h0;
    unique case (s_axil_araddr)
      REG_CTRL:      rdata_d = 32'h0;
      REG_INFO:      rdata_d = {INFO_MAGIC, 8'(N_CH), 16'(MAX_DELAY)};
      REG_OUT_SHIFT: rdata_d = {26'h0, sh_shift};
      REG_SAT_COUNT: rdata_d = sat_count;
      REG_LATENCY:   rdata_d = 32'(LATENCY);
      default: begin
        for (int k = 0; k < N_CH; k++) begin
          if (s_axil_araddr == ADDR_W'(REG_CH_BASE + CH_STRIDE*k))     rdata_d = sh_weight[k];
          if (s_axil_araddr == ADDR_W'(REG_CH_BASE + CH_STRIDE*k + 4)) rdata_d = {16'h0, sh_delay[k]};
        end
      end
    endcase
  end

  assign s_axil_arready = !s_axil_rvalid;
  assign s_axil_rresp   = 2'b00;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      s_axil_rvalid <= 1'b0;
      s_axil_rdata  <= '0;
    end else begin
      if (s_axil_arvalid && s_axil_arready) begin
        s_axil_rvalid <= 1'b1;
        s_axil_rdata  <= rdata_d;
      end else if (s_axil_rvalid && s_axil_rready) begin
        s_axil_rvalid <= 1'b0;
      end
    end
  end

endmodule : bf_axil_regs
