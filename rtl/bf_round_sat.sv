module bf_round_sat #(
  parameter int  IN_W    = 36,
  parameter int  OUT_W   = 16,
  parameter int  FRAC    = 15,
  parameter int  SHIFT_W = 6
) (
  input  logic                       clk,
  input  logic                       rst_n,
  input  logic                       ce,
  input  logic                       in_valid,
  input  logic        [SHIFT_W-1:0]  shift,
  input  logic signed [IN_W-1:0]     din,
  output logic                       out_valid,
  output logic signed [OUT_W-1:0]    dout,
  output logic                       sat
);

  localparam int W = IN_W + 1;

  localparam logic signed [W-1:0] MAX_OUT = W'((2**(OUT_W-1)) - 1);
  localparam logic signed [W-1:0] MIN_OUT = -W'(2**(OUT_W-1));

  logic        [SHIFT_W:0]  s;
  logic signed [W-1:0]      bias, rounded, shifted_q;
  logic                     vld1_q;

  always_comb begin
    s       = (SHIFT_W+1)'(FRAC) + {1'b0, shift};
    bias    = W'(1) <<< (s - 1'b1);
    rounded = W'(din) + bias;
  end

  always_ff @(posedge clk) begin
    if (ce) shifted_q <= rounded >>> s;
  end

  always_ff @(posedge clk) begin
    if (ce) begin
      if (shifted_q > MAX_OUT) begin
        dout <= MAX_OUT[OUT_W-1:0];
        sat  <= vld1_q;
      end else if (shifted_q < MIN_OUT) begin
        dout <= MIN_OUT[OUT_W-1:0];
        sat  <= vld1_q;
      end else begin
        dout <= shifted_q[OUT_W-1:0];
        sat  <= 1'b0;
      end
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      vld1_q    <= 1'b0;
      out_valid <= 1'b0;
    end else if (ce) begin
      vld1_q    <= in_valid;
      out_valid <= vld1_q;
    end
  end

endmodule : bf_round_sat
