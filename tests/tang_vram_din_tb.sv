// For other boards use the board's config.vh directory and src/sdram_cl2_3ch.v.
// iverilog -g2012 -i -I src/nano20k_gsu -s tang_vram_din_tb -o /tmp/vram_din \
//   src/snestang_top.v src/nano20k/sdram_nano.v tests/tang_vram_din_tb.sv && vvp /tmp/vram_din
module tang_vram_din_tb;
  snestang_top dut ();
  reg mclk = 0, fclk = 1, clkref = 0;
  always #1 fclk = ~fclk;
  always #4 mclk = ~mclk;
  reg [15:0] addr = 16'h1234;
  reg [7:0] lo = 8'h12, hi = 8'h34;
  reg we_n = 1;

  initial begin
    force dut.mclk = mclk;
    force dut.fclk = fclk;
    force dut.sdram_resetn = 0;
    force dut.DOT_CLK_CE = clkref;
    force dut.VRAM_OE_N = 1;
    force dut.VRAM1_WE_N = we_n;
    force dut.VRAM2_WE_N = we_n;
    force dut.VRAM1_ADDR = addr;
    force dut.VRAM2_ADDR = addr;
    force dut.VRAM1_D = lo;
    force dut.VRAM2_D = hi;
    dut.vram1_req = 0;
    dut.vram2_req = 0;
    @(posedge mclk);
    @(negedge fclk);
    force dut.sdram_resetn = 1;
    dut.sdram.normal = 1;
    dut.sdram.cycle  = 8'h01;
    clkref           = 1;
    @(posedge mclk);
    clkref <= 0;
    we_n   <= 0;
    force dut.sdram.do_refresh = 1;
    @(posedge mclk);
`ifdef NANO
    if (dut.sdram.cycle !== (dut.sdram.VRAM_LOOKAHEAD ? 8'h04 : 8'h02)) $fatal(1, "Unexpected Nano request cycle");
`else
    if (dut.sdram.cycle !== 8'h04) $fatal(1, "Expected shared request at cycle 2");
`endif
    @(negedge fclk);
    if ({dut.vram1_req, dut.vram2_req} !== 2'b11) $fatal(1, "Missing request toggles");
    addr = 16'h4321;
    we_n = 1;
    // Change each byte independently just before the cycle-4 capture.
    while (!dut.sdram.cycle[4]) @(negedge fclk);
    if (dut.sdram.refresh !== 0) $fatal(1, "Refresh collided with VRAM request");
    release dut.sdram.do_refresh;
    lo = 8'ha5;
    hi = 8'h5a;
    @(negedge fclk);
    if (dut.sdram.we_latch[2] !== 1'b1) $fatal(1, "Missing VRAM write");
    if (dut.sdram.addr_latch[2][15:1] !== 15'h1234) $fatal(1, "Expected registered address");
    if (dut.sdram.din_latch[2] !== 16'h5aa5) $fatal(1, "Expected live VRAM data");
    $display("PASS VRAM control, refresh and live write data");
    $finish;
  end
  initial #80 $fatal(1, "VRAM capture timeout");
endmodule

// @formatter: verible
