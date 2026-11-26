module bf_delay_line #(
  parameter int DATA_W    = 16,
  parameter int MAX_DELAY = 32,
  localparam int DLY_W    = (MAX_DELAY > 1) ? $clog2(MAX_DELAY) : 1
) (
  input  logic                     clk,
  input  logic                     rst_n,
  input  logic                     ce,
  input  logic                     in_valid,
  input  logic signed [DATA_W-1:0] in_re,
  input  logic signed [DATA_W-1:0] in_im,
  input  logic        [DLY_W-1:0]  delay,
  output logic                     out_valid,
  output logic signed [DATA_W-1:0] out_re,
  output logic signed [DATA_W-1:0] out_im
);

  (* shreg_extract = "yes" *) logic signed [DATA_W-1:0] sr_re [MAX_DELAY];
  (* shreg_extract = "yes" *) logic signed [DATA_W-1:0] sr_im [MAX_DELAY];

  initial begin
    for (int i = 0; i < MAX_DELAY; i++) begin
      sr_re[i] = '0;
      sr_im[i] = '0;
    end
  end

  always_ff @(posedge clk) begin
    if (ce && in_valid) begin
      sr_re[0] <= in_re;
      sr_im[0] <= in_im;
      for (int i = 1; i < MAX_DELAY; i++) begin
        sr_re[i] <= sr_re[i-1];
        sr_im[i] <= sr_im[i-1];
      end
    end
  end

  logic signed [DATA_W-1:0] tap_re, tap_im;
  always_comb begin
    if (delay == '0) begin
      tap_re = in_re;
      tap_im = in_im;
    end else begin
      tap_re = sr_re[delay - 1'b1];
      tap_im = sr_im[delay - 1'b1];
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      out_valid <= 1'b0;
      out_re    <= '0;
      out_im    <= '0;
    end else if (ce) begin
      out_valid <= in_valid;
      out_re    <= tap_re;
      out_im    <= tap_im;
    end
  end

endmodule : bf_delay_line
