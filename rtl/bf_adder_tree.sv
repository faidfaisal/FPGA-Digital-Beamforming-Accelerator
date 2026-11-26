module bf_adder_tree #(
  parameter int  N      = 8,
  parameter int  IN_W   = 33,
  localparam int LEVELS = (N > 1) ? $clog2(N) : 0,
  localparam int NP     = 1 << LEVELS,
  localparam int OUT_W  = IN_W + LEVELS
) (
  input  logic                          clk,
  input  logic                          rst_n,
  input  logic                          ce,
  input  logic                          in_valid,
  input  logic signed [N-1:0][IN_W-1:0] din,
  output logic                          out_valid,
  output logic signed [OUT_W-1:0]       dout
);

  logic signed [OUT_W-1:0] leaf [NP];

  always_comb begin
    for (int k = 0; k < NP; k++) begin
      if (k < N) leaf[k] = OUT_W'(signed'(din[k]));
      else       leaf[k] = '0;
    end
  end

  generate
    if (LEVELS == 0) begin : g_passthru
      assign dout      = leaf[0];
      assign out_valid = in_valid;

    end else begin : g_tree

      logic signed [OUT_W-1:0] tree [LEVELS+1][NP];
      logic        [LEVELS-1:0] vld_q;

      always_ff @(posedge clk) begin
        if (ce) begin
          for (int l = 1; l <= LEVELS; l++) begin
            for (int k = 0; k < (NP >> l); k++) begin
              if (l == 1) tree[l][k] <= leaf[2*k]      + leaf[2*k+1];
              else        tree[l][k] <= tree[l-1][2*k] + tree[l-1][2*k+1];
            end
          end
        end
      end

      always_ff @(posedge clk) begin
        if (!rst_n)  vld_q <= '0;
        else if (ce) vld_q <= LEVELS'({vld_q, in_valid});
      end

      assign dout      = tree[LEVELS][0];
      assign out_valid = vld_q[LEVELS-1];
    end
  endgenerate

endmodule : bf_adder_tree
