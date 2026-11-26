module bf_cmult #(
  parameter int  A_W = 16,
  parameter int  B_W = 16,
  localparam int P_W = A_W + B_W + 1
) (
  input  logic                  clk,
  input  logic                  rst_n,
  input  logic                  ce,
  input  logic                  in_valid,
  input  logic signed [A_W-1:0] a_re,
  input  logic signed [A_W-1:0] a_im,
  input  logic signed [B_W-1:0] b_re,
  input  logic signed [B_W-1:0] b_im,
  output logic                  out_valid,
  output logic signed [P_W-1:0] p_re,
  output logic signed [P_W-1:0] p_im
);

  logic signed [A_W-1:0] ar_q, ai_q;
  logic signed [B_W-1:0] br_q, bi_q;

  logic signed [A_W+B_W-1:0] rr_q, ii_q, ri_q, ir_q;

  logic [2:0] vld_q;

  always_ff @(posedge clk) begin
    if (ce) begin
      ar_q <= a_re;
      ai_q <= a_im;
      br_q <= b_re;
      bi_q <= b_im;

      rr_q <= ar_q * br_q;
      ii_q <= ai_q * bi_q;
      ri_q <= ar_q * bi_q;
      ir_q <= ai_q * br_q;

      p_re <= P_W'(rr_q) - P_W'(ii_q);
      p_im <= P_W'(ri_q) + P_W'(ir_q);
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n)  vld_q <= '0;
    else if (ce) vld_q <= {vld_q[1:0], in_valid};
  end

  assign out_valid = vld_q[2];

endmodule : bf_cmult
