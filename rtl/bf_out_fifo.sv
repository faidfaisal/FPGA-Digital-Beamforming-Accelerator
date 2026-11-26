module bf_out_fifo #(
  parameter int  WIDTH = 33,
  parameter int  DEPTH = 32,
  localparam int AW    = $clog2(DEPTH)
) (
  input  logic             clk,
  input  logic             rst_n,
  input  logic             wr_en,
  input  logic [WIDTH-1:0] wr_data,
  output logic             rd_valid,
  output logic [WIDTH-1:0] rd_data,
  input  logic             rd_ready,
  output logic             overflow
);

  (* ram_style = "distributed" *) logic [WIDTH-1:0] mem [DEPTH];

  logic [AW:0] wr_ptr, rd_ptr;
  logic        full, empty, do_rd;

  assign empty    = (wr_ptr == rd_ptr);
  assign full     = (wr_ptr[AW] != rd_ptr[AW]) && (wr_ptr[AW-1:0] == rd_ptr[AW-1:0]);
  assign rd_valid = !empty;
  assign rd_data  = mem[rd_ptr[AW-1:0]];
  assign do_rd    = rd_valid && rd_ready;

  always_ff @(posedge clk) begin
    if (wr_en && !full) mem[wr_ptr[AW-1:0]] <= wr_data;
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      wr_ptr   <= '0;
      rd_ptr   <= '0;
      overflow <= 1'b0;
    end else begin
      if (wr_en && !full) wr_ptr <= wr_ptr + 1'b1;
      if (wr_en &&  full) overflow <= 1'b1;
      if (do_rd)          rd_ptr <= rd_ptr + 1'b1;
    end
  end

endmodule : bf_out_fifo
