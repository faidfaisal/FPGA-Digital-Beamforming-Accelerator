`timescale 1ns/1ps

module tb_beamformer;

  import bf_pkg::*;

  localparam int N_CH        = 8;
  localparam int DATA_W      = 16;
  localparam int MAX_DELAY   = 32;
  localparam int MAX_SAMPLES = 16384;
  localparam int FRAME_LEN   = 256;
  localparam real CLK_NS     = 4.0;
  localparam int EXP_LATENCY = 1 + 3 + $clog2(N_CH) + 2 + 1;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  always #(CLK_NS/2) clk = ~clk;

  longint unsigned cycle = 0;
  always @(posedge clk) cycle <= cycle + 1;

  logic [N_CH*2*DATA_W-1:0] s_tdata  = '0;
  logic                     s_tvalid = 1'b0;
  logic                     s_tlast  = 1'b0;
  logic                     s_tready;
  logic [2*DATA_W-1:0]      m_tdata;
  logic                     m_tvalid;
  logic                     m_tlast;
  logic                     m_tready = 1'b1;

  logic [11:0] awaddr = '0;  logic awvalid = 1'b0; logic awready;
  logic [31:0] wdata  = '0;  logic [3:0] wstrb = '0; logic wvalid = 1'b0; logic wready;
  logic [1:0]  bresp;        logic bvalid;  logic bready = 1'b0;
  logic [11:0] araddr = '0;  logic arvalid = 1'b0; logic arready;
  logic [31:0] rdata;        logic [1:0] rresp; logic rvalid; logic rready = 1'b0;

  beamformer_top #(
    .N_CH      (N_CH),
    .DATA_W    (DATA_W),
    .MAX_DELAY (MAX_DELAY)
  ) dut (
    .clk            (clk),
    .rst_n          (rst_n),
    .s_axis_tdata   (s_tdata),
    .s_axis_tvalid  (s_tvalid),
    .s_axis_tlast   (s_tlast),
    .s_axis_tready  (s_tready),
    .m_axis_tdata   (m_tdata),
    .m_axis_tvalid  (m_tvalid),
    .m_axis_tlast   (m_tlast),
    .m_axis_tready  (m_tready),
    .s_axil_awaddr  (awaddr),
    .s_axil_awvalid (awvalid),
    .s_axil_awready (awready),
    .s_axil_wdata   (wdata),
    .s_axil_wstrb   (wstrb),
    .s_axil_wvalid  (wvalid),
    .s_axil_wready  (wready),
    .s_axil_bresp   (bresp),
    .s_axil_bvalid  (bvalid),
    .s_axil_bready  (bready),
    .s_axil_araddr  (araddr),
    .s_axil_arvalid (arvalid),
    .s_axil_arready (arready),
    .s_axil_rdata   (rdata),
    .s_axil_rresp   (rresp),
    .s_axil_rvalid  (rvalid),
    .s_axil_rready  (rready)
  );

  task automatic axil_write(input logic [11:0] a, input logic [31:0] d);
    @(negedge clk);
    awaddr = a; awvalid = 1'b1;
    wdata  = d; wstrb   = 4'hF; wvalid = 1'b1;
    bready = 1'b1;
    do @(posedge clk); while (!(awready && wready));
    @(negedge clk);
    awvalid = 1'b0; wvalid = 1'b0;
    do @(posedge clk); while (!bvalid);
    if (bresp != 2'b00) $error("AXI-Lite write to 0x%03h returned BRESP=%0d", a, bresp);
    @(negedge clk);
    bready = 1'b0;
  endtask

  task automatic axil_read(input logic [11:0] a, output logic [31:0] d);
    @(negedge clk);
    araddr = a; arvalid = 1'b1; rready = 1'b1;
    do @(posedge clk); while (!arready);
    @(negedge clk);
    arvalid = 1'b0;
    do @(posedge clk); while (!rvalid);
    d = rdata;
    @(negedge clk);
    rready = 1'b0;
  endtask

  logic [N_CH*2*DATA_W-1:0] stim_mem [MAX_SAMPLES];
  logic [2*DATA_W-1:0]      exp_mem  [MAX_SAMPLES];
  int    n_samples, n_sat_exp, n_writes;
  string vec_dir;
  bit    bp_en;

  int      out_idx   = 0;
  int      errors    = 0;
  longint  t_first_in  = -1;
  longint  t_first_out = -1;
  longint  t_last_out  = -1;
  bit      streaming   = 1'b0;

  logic [2*DATA_W-1:0] prev_m_tdata;
  logic                prev_m_tlast;
  bit                  prev_stall = 1'b0;

  always @(posedge clk) begin
    if (rst_n) begin

      if (prev_stall) begin
        if (!m_tvalid) begin
          $error("[%0t] m_axis_tvalid dropped while stalled", $time);
          errors++;
        end else if (m_tdata !== prev_m_tdata || m_tlast !== prev_m_tlast) begin
          $error("[%0t] m_axis_tdata/tlast changed while stalled", $time);
          errors++;
        end
      end
      prev_stall   = m_tvalid && !m_tready;
      prev_m_tdata = m_tdata;
      prev_m_tlast = m_tlast;

      if (streaming && s_tvalid && s_tready && t_first_in < 0) t_first_in = cycle;

      if (streaming && m_tvalid && m_tready) begin
        if (t_first_out < 0) t_first_out = cycle;
        t_last_out = cycle;
        if (out_idx >= n_samples) begin
          $error("[%0t] unexpected extra output beat 0x%08h", $time, m_tdata);
          errors++;
        end else begin
          if (m_tdata !== exp_mem[out_idx]) begin
            if (errors < 20)
              $error("[%0t] sample %0d: got I=%0d Q=%0d  expected I=%0d Q=%0d", $time, out_idx,
                     $signed(m_tdata[15:0]), $signed(m_tdata[31:16]),
                     $signed(exp_mem[out_idx][15:0]), $signed(exp_mem[out_idx][31:16]));
            errors++;
          end
          if (m_tlast !== ((out_idx % FRAME_LEN) == FRAME_LEN - 1)) begin
            if (errors < 20) $error("[%0t] tlast mismatch at sample %0d", $time, out_idx);
            errors++;
          end
        end
        out_idx++;
      end
    end
  end

  always @(negedge clk) begin
    if (bp_en) m_tready = ($urandom_range(0, 99) >= 30);
    else       m_tready = 1'b1;
  end

  task automatic drive_stream();
    int  i = 0;
    bit  accepted = 1'b0;
    while (i < n_samples) begin
      @(negedge clk);
      if (accepted) begin
        s_tvalid = 1'b0;
        accepted = 1'b0;
      end
      if (!s_tvalid && (!bp_en || $urandom_range(0, 99) >= 20)) begin
        s_tdata  = stim_mem[i];
        s_tlast  = ((i % FRAME_LEN) == FRAME_LEN - 1);
        s_tvalid = 1'b1;
      end
      @(posedge clk);
      if (s_tvalid && s_tready) begin
        i++;
        accepted = 1'b1;
      end
    end
    @(negedge clk);
    s_tvalid = 1'b0;
    s_tlast  = 1'b0;
  endtask

  initial begin : watchdog
    wait (streaming);
    repeat (n_samples * 20 + 1000) @(posedge clk);
    $fatal(1, "TIMEOUT: received %0d / %0d samples", out_idx, n_samples);
  end

  initial begin : main
    int          fd, seed, r;
    logic [31:0] a, d, rd;

    if (!$value$plusargs("VEC=%s", vec_dir)) vec_dir = "tests/vectors/broadside_uniform";
    bp_en = $test$plusargs("BP");
    if ($value$plusargs("SEED=%d", seed)) void'($urandom(seed));
    if ($test$plusargs("DUMP")) begin
      $dumpfile("waves.vcd");
      $dumpvars(0, tb_beamformer);
    end

    $display("");
    $display("==============================================================");
    $display(" FPGA Digital Beamformer - regression");
    $display("   vectors      : %s", vec_dir);
    $display("   back-pressure: %s", bp_en ? "ON (random)" : "off");
    $display("==============================================================");

    fd = $fopen({vec_dir, "/config.txt"}, "r");
    if (fd == 0) $fatal(1, "cannot open %s/config.txt (run `make vectors`)", vec_dir);
    r = $fscanf(fd, "%d %d %d\n", n_samples, n_sat_exp, n_writes);
    if (n_samples > MAX_SAMPLES) $fatal(1, "too many samples (%0d)", n_samples);
    $readmemh({vec_dir, "/stim.hex"},     stim_mem, 0, n_samples - 1);
    $readmemh({vec_dir, "/expected.hex"}, exp_mem,  0, n_samples - 1);

    repeat (10) @(posedge clk);
    @(negedge clk) rst_n = 1'b1;
    repeat (5) @(posedge clk);

    axil_read(REG_INFO, rd);
    if (rd[31:24] != INFO_MAGIC || rd[23:16] != N_CH || rd[15:0] != MAX_DELAY) begin
      $error("INFO register mismatch: 0x%08h", rd);
      errors++;
    end
    axil_read(REG_LATENCY, rd);
    if (rd != EXP_LATENCY) begin
      $error("LATENCY register = %0d, expected %0d", rd, EXP_LATENCY);
      errors++;
    end
    $display("  core INFO ok : N_CH=%0d MAX_DELAY=%0d LATENCY=%0d cycles", N_CH, MAX_DELAY, rd);

    for (int k = 0; k < n_writes; k++) begin
      r = $fscanf(fd, "%h %h\n", a, d);
      axil_write(a[11:0], d);
    end
    $fclose(fd);

    axil_read(REG_CH_BASE, rd);
    $display("  CH0 weight   : W_RE=%0d W_IM=%0d", $signed(rd[15:0]), $signed(rd[31:16]));

    repeat (4) @(posedge clk);
    streaming = 1'b1;
    drive_stream();
    wait (out_idx == n_samples);
    repeat (20) @(posedge clk);

    axil_read(REG_SAT_COUNT, rd);
    if (rd != n_sat_exp) begin
      $error("SAT_COUNT = %0d, expected %0d", rd, n_sat_exp);
      errors++;
    end

    if (!bp_en && (t_first_out - t_first_in) != EXP_LATENCY) begin
      $error("measured latency %0d != %0d", t_first_out - t_first_in, EXP_LATENCY);
      errors++;
    end

    $display("--------------------------------------------------------------");
    $display("  samples checked : %0d", out_idx);
    $display("  saturations     : %0d (expected %0d)", rd, n_sat_exp);
    $display("  first-out lat.  : %0d cycles", t_first_out - t_first_in);
    $display("  throughput      : %0.3f samples/clk",
             real'(n_samples) / real'(t_last_out - t_first_in - EXP_LATENCY + 1));
    $display("--------------------------------------------------------------");
    if (errors == 0) begin
      $display("  *** PASS ***");
      $display("==============================================================");
      $finish;
    end else begin
      $display("  *** FAIL *** (%0d errors)", errors);
      $display("==============================================================");
      $fatal(1, "test failed");
    end
  end

endmodule : tb_beamformer
