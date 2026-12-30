// From src/iosys, run with the board config and the selected IOSys module:
// iverilog -g2012 -i -I../nano20k_gsu -s tang_logo_tb -o /tmp/tang_logo \
//   iosys_serv.v ../snestang_top.v textdisp.v textdisp_ram.v ../../tests/tang_logo_tb.sv
// vvp /tmp/tang_logo
module tang_logo_tb;
  snestang_top dut ();
  reg hclk = 0;
  reg [7:0] x = 0, y = 0;
  reg [ 7:0] original[0:125];
  reg [71:0] fx      [ 0:13];
  reg        lit;
  always #5 hclk = ~hclk;

`ifdef CHIP_GSU
  localparam [14:0] GREEN = 15'b00101_11000_00010;
`else
  localparam [14:0] GREEN = 15'b00000_10101_00000;
`endif

  initial begin
    $readmemh("logo/logo_tang.hex", original);
    $readmemb("logo/snestang_fx.txt", fx);
    force dut.hclk = hclk;
    force dut.overlay_x = x;
    force dut.overlay_y = y;
    force dut.iosys_resetn = 0;
    repeat (3) @(negedge hclk);
    force dut.iosys_resetn = 1;
    for (y = 201; y < 215; y = y + 1) begin
      for (x = 92; x < 164; x = x + 1) begin
        repeat (3) @(negedge hclk);
        lit = original[(y-201)*9+(x-92)/8][(x-92)%8];
`ifdef CHIP_GSU
        if ((y >= 204 || x < 152) && lit !== fx[y-201][163-x]) $fatal(1, "Original lettering changed at %0d,%0d", x, y);
        lit = fx[y-201][163-x];
`endif
        if ($isunknown(lit) || dut.overlay_color !== (lit ? GREEN : 15'b0))
          $fatal(1, "Unexpected logo pixel at %0d,%0d", x, y);
      end
    end
    $display("PASS Tang logo");
    $finish;
  end
endmodule

// @formatter: verible
