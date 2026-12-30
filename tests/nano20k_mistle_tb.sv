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

  // Decode the same SPI reports with the original button order as well.
  wire [11:0] original_p1, original_p2;
  mistle_hid #(
      .SWAP_AB_XY(0)
  ) original (
      .clk           (mclk),
      .reset         (dut.reset),
      .data_in_strobe(dut.mcu_hid_strobe),
      .data_in_start (dut.mcu_start),
      .data_in       (dut.mcu_data_out),
      .db9_port      (6'b0),
      .iack          (1'b1),
      .joystick0     (original_p1),
      .joystick1     (original_p2)
  );

  function automatic [11:0] original_order(input reg [11:0] buttons);
    original_order = {buttons[11:10], buttons[1:0], buttons[7:2], buttons[9:8]};
  endfunction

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
    if (original_p1 !== original_order(p1) || original_p2 !== original_order(p2))
      $fatal(1, "Original button order mismatch: %h %h", original_p1, original_p2);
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
    send_report(56'h01_03_01_20_00_00_02);  // P2 A + R
    check_pads(12'h084, 12'h900);
    send_report(56'h01_03_00_00_00_00_00);
    check_pads(0, 12'h900);

    // Companion bits 4 through 7 map to B, A, Y, X on both pads.
    send_report(56'h01_03_00_10_00_00_00);
    send_report(56'h01_03_01_40_00_00_00);
    check_pads(12'h001, 12'h002);
    send_report(56'h01_03_00_20_00_00_00);
    send_report(56'h01_03_01_80_00_00_00);
    check_pads(12'h100, 12'h200);
    send_report(56'h01_03_00_40_00_00_00);
    send_report(56'h01_03_01_10_00_00_00);
    check_pads(12'h002, 12'h001);
    send_report(56'h01_03_00_80_00_00_00);
    check_pads(12'h200, 12'h001);
    force dut.resetn = 0;
    @(negedge mclk);
    check_pads(0, 0);
    $display("PASS Nano 20K Companion input");
    $finish;
  end
endmodule

// @formatter: verible
