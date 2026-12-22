// iverilog -g2012 -i -I src/nano20k/mistle_controller -s nano20k_mistle_tb -o /tmp/nano_mistle src/snestang_top.v src/mistle/{mcu_spi,hid}.v src/iosys/iosys_serv.v tests/nano20k_mistle_tb.sv && vvp /tmp/nano_mistle
`timescale 1ns / 1ps

module nano20k_mistle_tb;
  reg mclk = 0;
  reg ss = 0;
  reg sclk = 0;
  reg mosi = 0;
  always #23.148 mclk = ~mclk;

  snestang_top dut (
      .s0     (1'b0),
      .s1     (1'b0),
      .mcu_ss (ss),
      .mcu_clk(sclk),
      .mcu_din(mosi)
  );

  // Mode 1, 20 MHz. Send target, command, pad index, buttons, X, Y, extra buttons.
  task automatic send_report(input reg [55:0] report);
    ss = 0;
    for (integer i = 55; i >= 0; i--) begin
      #25 sclk = 1;
      mosi = report[i];
      #25 sclk = 0;
    end
    #25 ss = 1;
    repeat (5) @(negedge mclk);
  endtask

  task automatic check_pads(input reg [11:0] p1, input reg [11:0] p2);
    if (dut.iosys.joy1 !== p1 || dut.iosys.joy2 !== p2)
      $fatal(1, "SERV pads %h %h, expected %h %h", dut.iosys.joy1, dut.iosys.joy2, p1, p2);
    if (dut.joy1_snes_mapped !== p1 || dut.joy2_snes_mapped !== p2) $fatal(1, "SNES pad mismatch");
  endtask

  initial begin
    force dut.mclk = mclk;
    force dut.resetn = 0;
    #1 ss = 1;
    repeat (4) @(negedge mclk);
    force dut.resetn = 1;
    check_pads(0, 0);
    send_report(56'h01_03_00_01_00_00_04);  // P1 Select + Right
    check_pads(12'h084, 0);
    send_report(56'h01_03_01_20_00_00_02);  // P2 B + R
    check_pads(12'h084, 12'h801);
    send_report(56'h01_03_00_00_00_00_00);
    check_pads(0, 12'h801);
    force dut.resetn = 0;
    @(negedge mclk);
    check_pads(0, 0);
    $display("PASS Nano 20K Companion input");
    $finish;
  end
endmodule

// @formatter: verible
